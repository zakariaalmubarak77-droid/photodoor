import AVFoundation
import Photos
import UIKit
import CoreImage

/// Records real video on the phone (no sound) and saves it to the Photos library.
/// Recording keeps running whatever the screen shows, so the app can cover the screen with black or a picture.
final class Recorder: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = Recorder()

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "zacam.session")
    private var videoInput: AVCaptureDeviceInput?
    private let movieOutput = AVCaptureMovieFileOutput()

    // Live view (second phone on the same Wi-Fi): a second output gives small JPEG frames to the LiveServer.
    private let dataOutput = AVCaptureVideoDataOutput()
    private let dataQueue = DispatchQueue(label: "zacam.frames")
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var lastFrame = 0.0
    /// Whether the live frame output should be attached to the session. Set before recording starts.
    var liveWanted = false

    /// Frames per second: 30, 60, 120 or 240. Kept between launches. 120/240 are slow-motion (1080p/720p only).
    @Published var fps: Int = {
        let v = UserDefaults.standard.integer(forKey: "zacamFPS")
        return [30, 60, 120, 240].contains(v) ? v : 30
    }()

    /// Zoom: the device zoom factor that equals the UI's "1×" (the main wide lens). Ultra-wide sits below it.
    private var anchorZoom: CGFloat = 1
    /// The zoom range in UI "×" units (e.g. 0.5 … 10), for the live page's slider.
    private(set) var zoomMinX: Double = 1
    private(set) var zoomMaxX: Double = 1

    @Published private(set) var ready = false
    @Published private(set) var recording = false
    @Published private(set) var saving = false
    @Published var front = false
    /// 2160 (4K), 1080 or 720. Kept between launches.
    @Published var quality: Int = {
        let v = UserDefaults.standard.integer(forKey: "zacamQuality")
        return [2160, 1080, 720].contains(v) ? v : 2160
    }()

    /// Simulator / tests: no real camera, so skip the capture work.
    var demo = false

    /// true once the owner (or a background interruption) asked to stop — tells the app whether to close after saving.
    private(set) var userStopped = false
    private var confirmedStart = false
    private var tempURL: URL?

    /// Called on the main thread when recording really began (true) or failed to begin (false).
    var onStarted: ((Bool) -> Void)?
    /// Called on the main thread after a stop, with whether the video was saved.
    var onSaved: ((Bool) -> Void)?

    static var permission: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    // MARK: setup

    func prepare(_ done: ((Bool) -> Void)? = nil) {
        if demo { ready = true; done?(true); return }
        switch Recorder.permission {
        case .authorized:
            configure(done)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                if ok { self.configure(done) } else { DispatchQueue.main.async { done?(false) } }
            }
        default:
            DispatchQueue.main.async { done?(false) }
        }
    }

    private func dims(for q: Int) -> (Int, Int) {
        switch q {
        case 2160: return (3840, 2160)
        case 1080: return (1920, 1080)
        default: return (1280, 720)
        }
    }

    /// The best back camera: the triple lens (0.5× + 1× + 3×) if present, then dual, then plain wide.
    private func bestDevice(_ useFront: Bool) -> AVCaptureDevice? {
        if !useFront {
            if let d = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back) { return d }
            if let d = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back) { return d }
            if let d = AVCaptureDevice.default(.builtInDualCamera, for: .video, position: .back) { return d }
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: useFront ? .front : .back)
    }

    private func configure(_ done: ((Bool) -> Void)?) {
        sessionQueue.async {
            if self.videoInput == nil {
                self.session.beginConfiguration()
                self.session.sessionPreset = .inputPriority
                self.setCameraLocked(self.front)
                if !self.session.outputs.contains(self.movieOutput), self.session.canAddOutput(self.movieOutput) {
                    self.session.addOutput(self.movieOutput)
                }
                self.addDataOutputLocked()
                self.session.commitConfiguration()
            }
            if !self.session.isRunning { self.session.startRunning() }
            let ok = self.session.isRunning && self.videoInput != nil
            DispatchQueue.main.async { self.ready = ok; done?(ok) }
        }
    }

    private func setCameraLocked(_ useFront: Bool) {
        guard let device = bestDevice(useFront), let input = try? AVCaptureDeviceInput(device: device) else { return }
        if let old = videoInput { session.removeInput(old) }
        guard session.canAddInput(input) else { return }
        session.addInput(input); videoInput = input
        session.sessionPreset = .inputPriority
        applyFormatLocked(device)
        computeZoomLocked(device)
    }

    /// Pick the device format that matches the chosen resolution and reaches the chosen fps (4K60, 1080p240, …).
    private func applyFormatLocked(_ device: AVCaptureDevice) {
        let target = dims(for: quality)
        let want = Double(fps)
        var best: AVCaptureDevice.Format?
        var bestScore = -1.0
        for f in device.formats {
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            guard Int(d.width) == target.0 && Int(d.height) == target.1 else { continue }
            let maxR = f.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 0
            var score = 0.0
            if maxR + 0.5 >= want { score += 1000 }       // reaches the wanted fps
            score += min(maxR, 300)                        // otherwise, the higher the better
            if !f.isVideoBinned { score += 40 }
            if score > bestScore { bestScore = score; best = f }
        }
        guard let fmt = best else { return }               // nothing matched — keep the default format
        do {
            try device.lockForConfiguration()
            device.activeFormat = fmt
            let cap = fmt.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 30
            let use = min(want, cap)
            let dur = CMTime(value: 1, timescale: CMTimeScale(use.rounded()))
            device.activeVideoMinFrameDuration = dur
            device.activeVideoMaxFrameDuration = dur
            device.unlockForConfiguration()
        } catch {}
    }

    /// Work out the UI zoom range (0.5×, 1×, 3× …) from the lens switch-over points, and start at 1× (main lens).
    private func computeZoomLocked(_ device: AVCaptureDevice) {
        let switchovers = device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
        anchorZoom = switchovers.first ?? 1
        let minDev = device.minAvailableVideoZoomFactor
        let maxDev = min(device.maxAvailableVideoZoomFactor, anchorZoom * 10)
        zoomMinX = Double(minDev / anchorZoom)
        zoomMaxX = Double(maxDev / anchorZoom)
        LiveServer.shared.zoomMinX = zoomMinX
        LiveServer.shared.zoomMaxX = zoomMaxX
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = max(minDev, min(anchorZoom, maxDev))
            device.unlockForConfiguration()
        } catch {}
    }

    func switchCamera() {
        front.toggle()
        if demo { return }
        sessionQueue.async {
            self.session.beginConfiguration()
            self.setCameraLocked(self.front)
            self.applyDataOrientationLocked()
            self.session.commitConfiguration()
        }
    }

    // MARK: live frames + zoom

    /// Attach or detach the live-frame output. Only call while NOT recording (we are on the setup screen then).
    func setLive(_ on: Bool) {
        liveWanted = on
        LiveServer.shared.onZoom = { [weak self] x in self?.setUIZoom(Double(x)) }
        if demo { return }
        sessionQueue.async {
            self.session.beginConfiguration()
            if on {
                self.addDataOutputLocked()
            } else if self.session.outputs.contains(self.dataOutput) {
                self.dataOutput.setSampleBufferDelegate(nil, queue: nil)
                self.session.removeOutput(self.dataOutput)
            }
            self.session.commitConfiguration()
        }
    }

    private func addDataOutputLocked() {
        guard liveWanted else { return }
        if !session.outputs.contains(dataOutput), session.canAddOutput(dataOutput) {
            dataOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            dataOutput.alwaysDiscardsLateVideoFrames = true
            dataOutput.setSampleBufferDelegate(self, queue: dataQueue)
            session.addOutput(dataOutput)
        }
        applyDataOrientationLocked()
    }

    private func applyDataOrientationLocked() {
        guard let c = dataOutput.connection(with: .video) else { return }
        if #available(iOS 17.0, *) {
            if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        } else if c.isVideoOrientationSupported {
            c.videoOrientation = .portrait
        }
        if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = front }
    }

    /// Set by the viewer on the other phone, in UI "×" units (0.5 = ultra-wide, 1 = main, 3 = tele …).
    /// Real optical lens switching happens automatically as the zoom crosses the switch-over points.
    func setUIZoom(_ x: Double) {
        if demo { return }
        sessionQueue.async {
            guard let device = self.videoInput?.device else { return }
            do {
                try device.lockForConfiguration()
                let dev = CGFloat(x) * self.anchorZoom
                device.videoZoomFactor = max(device.minAvailableVideoZoomFactor, min(dev, device.maxAvailableVideoZoomFactor))
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard LiveServer.shared.streaming else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastFrame < 0.1 { return }          // ~10 frames a second is plenty for a live view
        lastFrame = now
        guard let px = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var ci = CIImage(cvPixelBuffer: px)
        let w = ci.extent.width
        guard w > 1 else { return }
        let scale = 480 / w
        ci = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = ciContext.createCGImage(ci, from: ci.extent) else { return }
        if let d = UIImage(cgImage: cg).jpegData(compressionQuality: 0.4) { LiveServer.shared.setFrame(d) }
    }

    func setQuality(_ q: Int) {
        guard [2160, 1080, 720].contains(q) else { return }
        quality = q
        UserDefaults.standard.set(q, forKey: "zacamQuality")
        reconfigureFormat()
    }

    func setFps(_ f: Int) {
        guard [30, 60, 120, 240].contains(f) else { return }
        fps = f
        UserDefaults.standard.set(f, forKey: "zacamFPS")
        reconfigureFormat()
    }

    private func reconfigureFormat() {
        if demo { return }
        sessionQueue.async {
            guard let device = self.videoInput?.device else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .inputPriority
            self.applyFormatLocked(device)
            self.computeZoomLocked(device)
            self.applyDataOrientationLocked()
            self.session.commitConfiguration()
        }
    }

    // MARK: recording

    func start() {
        if recording { return }
        userStopped = false
        confirmedStart = false
        if demo {
            confirmedStart = true
            recording = true
            onStarted?(true)
            return
        }
        sessionQueue.async {
            guard self.session.isRunning, self.videoInput != nil else {
                DispatchQueue.main.async { self.onStarted?(false) }
                return
            }
            if let c = self.movieOutput.connection(with: .video) {
                if #available(iOS 17.0, *) {
                    if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
                } else if c.isVideoOrientationSupported {
                    c.videoOrientation = .portrait
                }
                if c.isVideoMirroringSupported {
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = self.front
                }
            } else {
                DispatchQueue.main.async { self.onStarted?(false) }
                return
            }
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("ZaCam-\(df.string(from: Date())).mov")
            try? FileManager.default.removeItem(at: url)
            self.tempURL = url
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
            // Backstop: if neither delegate fires, report a failed start.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if !self.confirmedStart && !self.recording { self.onStarted?(false) }
            }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        confirmedStart = true
        DispatchQueue.main.async {
            self.recording = true
            self.onStarted?(true)
        }
    }

    /// Stops recording; the finished file is then saved to Photos. Safe to call on background too (nothing is lost).
    func stopAndSave() {
        userStopped = true
        if demo {
            recording = false
            saving = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                self.saving = false
                self.onSaved?(true)
            }
            return
        }
        sessionQueue.async {
            if self.movieOutput.isRecording {
                DispatchQueue.main.async { self.saving = true }
                self.movieOutput.stopRecording()
            }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        // Never started → this was a failed start, not a finished recording.
        if !confirmedStart {
            try? FileManager.default.removeItem(at: outputFileURL)
            DispatchQueue.main.async { self.recording = false; self.saving = false; self.onStarted?(false) }
            return
        }
        DispatchQueue.main.async { self.recording = false; self.saving = true }
        let size = (try? FileManager.default.attributesOfItem(atPath: outputFileURL.path)[.size] as? NSNumber)??.intValue ?? 0
        if size < 20_000 {
            try? FileManager.default.removeItem(at: outputFileURL)
            DispatchQueue.main.async { self.saving = false; self.onSaved?(false) }
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { self.saving = false; self.onSaved?(false) }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: outputFileURL)
            } completionHandler: { ok, _ in
                try? FileManager.default.removeItem(at: outputFileURL)
                DispatchQueue.main.async { self.saving = false; self.onSaved?(ok) }
            }
        }
    }
}
