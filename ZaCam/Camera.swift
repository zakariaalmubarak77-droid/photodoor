import AVFoundation
import Photos
import UIKit

/// Records real video on the phone (no sound) and saves it to the Photos library.
/// Recording keeps running whatever the screen shows, so the app can cover the screen with black or a picture.
final class Recorder: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    static let shared = Recorder()

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "zacam.session")
    private var videoInput: AVCaptureDeviceInput?
    private let movieOutput = AVCaptureMovieFileOutput()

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
    private var tempURL: URL?
    /// Called on the main thread after a finished recording is saved (true) or failed (false).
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
            done?(false)
        }
    }

    private func preset(for q: Int) -> AVCaptureSession.Preset {
        switch q {
        case 2160: return .hd4K3840x2160
        case 1080: return .hd1920x1080
        default: return .hd1280x720
        }
    }

    private func configure(_ done: ((Bool) -> Void)?) {
        sessionQueue.async {
            self.session.beginConfiguration()
            let want = self.preset(for: self.quality)
            self.session.sessionPreset = self.session.canSetSessionPreset(want) ? want : .high
            self.setCameraLocked(self.front)
            if !self.session.outputs.contains(self.movieOutput), self.session.canAddOutput(self.movieOutput) {
                self.session.addOutput(self.movieOutput)
            }
            self.session.commitConfiguration()
            if !self.session.isRunning { self.session.startRunning() }
            let ok = self.session.isRunning
            DispatchQueue.main.async { self.ready = ok; done?(ok) }
        }
    }

    private func setCameraLocked(_ useFront: Bool) {
        let pos: AVCaptureDevice.Position = useFront ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        if let old = videoInput { session.removeInput(old) }
        if session.canAddInput(input) { session.addInput(input); videoInput = input }
    }

    func switchCamera() {
        front.toggle()
        if demo { return }
        sessionQueue.async {
            self.session.beginConfiguration()
            self.setCameraLocked(self.front)
            self.session.commitConfiguration()
        }
    }

    func setQuality(_ q: Int) {
        guard [2160, 1080, 720].contains(q) else { return }
        quality = q
        UserDefaults.standard.set(q, forKey: "zacamQuality")
        if demo { return }
        sessionQueue.async {
            self.session.beginConfiguration()
            let want = self.preset(for: q)
            self.session.sessionPreset = self.session.canSetSessionPreset(want) ? want : .high
            self.session.commitConfiguration()
        }
    }

    // MARK: recording

    func start() {
        if recording { return }
        if demo { recording = true; return }
        sessionQueue.async {
            guard self.session.isRunning else { return }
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
            }
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("ZaCam-\(df.string(from: Date())).mov")
            try? FileManager.default.removeItem(at: url)
            self.tempURL = url
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
            DispatchQueue.main.async { self.recording = true }
        }
    }

    /// Stops recording; the finished file is then saved to Photos. Safe to call on background too (nothing is lost).
    func stopAndSave() {
        if demo {
            recording = false
            saving = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                self.saving = false
                self.onSaved?(true)
            }
            return
        }
        guard recording else { return }
        sessionQueue.async {
            if self.movieOutput.isRecording {
                DispatchQueue.main.async { self.saving = true }
                self.movieOutput.stopRecording()
            }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        DispatchQueue.main.async { self.recording = false; self.saving = true }
        let exists = FileManager.default.fileExists(atPath: outputFileURL.path)
        if !exists {
            DispatchQueue.main.async { self.saving = false; self.onSaved?(false) }
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                try? FileManager.default.removeItem(at: outputFileURL)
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
