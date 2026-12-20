import AVFoundation
import CoreImage
import UIKit

/// Runs the phone camera and keeps the latest frame as a small JPEG for the laptop page.
/// Frames are only encoded while the laptop is actually watching, so an idle camera costs little.
final class CamEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = CamEngine()

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "zacam.session")
    private let videoQueue = DispatchQueue(label: "zacam.video")
    private let output = AVCaptureVideoDataOutput()
    private var input: AVCaptureDeviceInput?
    private let ci = CIContext(options: [.cacheIntermediates: false])

    private let lock = NSLock()
    private var frame: Data?
    private var frameNo = 0
    private var waiters: [Int: (Int, Data?) -> Void] = [:]
    private var waiterID = 0
    private var photoWaiters: [(Data?) -> Void] = []
    private var lastEncoded: CFAbsoluteTime = 0
    private var lastDemand: CFAbsoluteTime = 0

    private var _running = false
    private var _front = false
    private var _torch = false
    /// Chosen picture height: 2160 (4K), 1080, 720 or 480. Kept between launches.
    private var _level: Int = {
        let v = UserDefaults.standard.integer(forKey: "zacamLevel")
        return [2160, 1080, 720, 480].contains(v) ? v : 2160
    }()
    /// The height the camera really gives at the chosen level (an older phone may not have 4K).
    private var _actual: Int = 0

    /// Drawn test frames instead of the real camera (simulator and automatic tests).
    var demo = false
    private var demoTimer: DispatchSourceTimer?

    /// Called on the main queue whenever running / camera / torch changes.
    var onState: (() -> Void)?

    var running: Bool { lock.lock(); defer { lock.unlock() }; return _running }
    var front: Bool { lock.lock(); defer { lock.unlock() }; return _front }
    var torch: Bool { lock.lock(); defer { lock.unlock() }; return _torch }
    var level: Int { lock.lock(); defer { lock.unlock() }; return _level }
    var actual: Int { lock.lock(); defer { lock.unlock() }; return _actual }

    /// Longest side of the picture sent to the laptop, JPEG quality and frames a second for each level.
    private static func spec(_ level: Int) -> (long: CGFloat, quality: CGFloat, fps: Double) {
        switch level {
        case 2160: return (3840, 0.82, 10)
        case 1080: return (1920, 0.78, 15)
        case 720: return (1280, 0.65, 20)
        default: return (854, 0.55, 25)
        }
    }

    func setLevel(_ l: Int) {
        guard [2160, 1080, 720, 480].contains(l) else { return }
        UserDefaults.standard.set(l, forKey: "zacamLevel")
        lock.lock(); _level = l; let was = _running; if demo { _actual = l }; lock.unlock()
        if was && !demo {
            sessionQueue.async { self.configureAndRun(nil) }
        } else {
            notify()
        }
    }
    var hasTorch: Bool {
        if demo { return !front }
        return input?.device.hasTorch ?? false
    }
    /// True when the laptop asked for a frame in the last few seconds.
    var watched: Bool {
        lock.lock(); defer { lock.unlock() }
        return CFAbsoluteTimeGetCurrent() - lastDemand < 4
    }

    static var permission: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    // MARK: start / stop

    func start(front wantFront: Bool? = nil, done: ((Bool) -> Void)? = nil) {
        if let f = wantFront {
            lock.lock(); _front = f; lock.unlock()
        }
        if demo {
            lock.lock(); _actual = _level; lock.unlock()
            startDemo()
            finish(true, done)
            return
        }
        switch CamEngine.permission {
        case .authorized:
            sessionQueue.async { self.configureAndRun(done) }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                if ok {
                    self.sessionQueue.async { self.configureAndRun(done) }
                } else {
                    self.finish(false, done)
                }
            }
        default:
            finish(false, done)
        }
    }

    func stop() {
        if demo {
            demoTimer?.cancel()
            demoTimer = nil
            lock.lock(); _running = false; _torch = false; frame = nil; lock.unlock()
            notify()
            return
        }
        sessionQueue.async {
            self.setTorchLocked(false)
            if self.session.isRunning { self.session.stopRunning() }
            self.lock.lock(); self._running = false; self._torch = false; self.frame = nil; self.lock.unlock()
            self.notify()
        }
    }

    func switchCamera(front f: Bool) {
        lock.lock(); let was = _running; _front = f; lock.unlock()
        if demo { lock.lock(); _torch = false; lock.unlock(); notify(); return }
        if was {
            sessionQueue.async { self.configureAndRun(nil) }
        } else {
            notify()
        }
    }

    func setTorch(_ on: Bool) {
        if demo {
            lock.lock(); _torch = on && !_front; lock.unlock()
            notify()
            return
        }
        sessionQueue.async {
            self.setTorchLocked(on)
            self.notify()
        }
    }

    private func finish(_ ok: Bool, _ done: ((Bool) -> Void)?) {
        notify()
        if let done = done { DispatchQueue.main.async { done(ok) } }
    }

    private func notify() {
        DispatchQueue.main.async { self.onState?() }
    }

    private func configureAndRun(_ done: ((Bool) -> Void)?) {
        let position: AVCaptureDevice.Position = front ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let newInput = try? AVCaptureDeviceInput(device: device) else {
            finish(false, done)
            return
        }
        setTorchLocked(false)
        let lv = level
        session.beginConfiguration()
        if let old = input { session.removeInput(old) }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            input = newInput
        }
        var presets: [AVCaptureSession.Preset] = []
        if lv >= 2160 { presets.append(.hd4K3840x2160) }
        if lv >= 1080 { presets.append(.hd1920x1080) }
        presets += [.hd1280x720, .high]
        for p in presets where session.canSetSessionPreset(p) {
            session.sessionPreset = p
            break
        }
        if !session.outputs.contains(output) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: videoQueue)
            if session.canAddOutput(output) { session.addOutput(output) }
        }
        if let c = output.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            } else if c.isVideoOrientationSupported {
                c.videoOrientation = .portrait
            }
            if c.isVideoMirroringSupported {
                c.automaticallyAdjustsVideoMirroring = false
                c.isVideoMirrored = false
            }
        }
        session.commitConfiguration()
        // Fewer frames at the big sizes keep the phone cool and the Wi-Fi fast enough.
        let rate: Int32 = lv >= 1080 ? 15 : 30
        if (try? device.lockForConfiguration()) != nil {
            let d = CMTime(value: 1, timescale: rate)
            let ok = device.activeFormat.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= Double(rate) && $0.maxFrameRate >= Double(rate) }
            if ok {
                device.activeVideoMinFrameDuration = d
                device.activeVideoMaxFrameDuration = d
            }
            device.unlockForConfiguration()
        }
        let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        lock.lock(); _actual = Int(min(dims.width, dims.height)); lock.unlock()
        if !session.isRunning { session.startRunning() }
        lock.lock(); _running = session.isRunning; lock.unlock()
        finish(session.isRunning, done)
    }

    private func setTorchLocked(_ on: Bool) {
        guard let d = input?.device, d.hasTorch else {
            lock.lock(); _torch = false; lock.unlock()
            return
        }
        if (try? d.lockForConfiguration()) != nil {
            if on, d.isTorchModeSupported(.on) {
                try? d.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else if d.isTorchModeSupported(.off) {
                d.torchMode = .off
            }
            d.unlockForConfiguration()
        }
        lock.lock(); _torch = on && d.torchMode == .on; lock.unlock()
    }

    // MARK: frames

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        let sp = CamEngine.spec(_level)
        let wantPhoto = !photoWaiters.isEmpty
        let wantFrame = (now - lastDemand < 4) && (now - lastEncoded >= 1.0 / sp.fps)
        lock.unlock()
        if !wantPhoto && !wantFrame { return }
        let image = CIImage(cvPixelBuffer: pb)
        if wantPhoto {
            // Taken from the video frame: full size of the chosen level, and no shutter sound on the phone.
            deliverPhoto(jpeg(image, quality: 0.93))
        }
        if wantFrame {
            let longSide = max(image.extent.width, image.extent.height)
            let scale = min(1, sp.long / max(longSide, 1))
            let small = scale < 1 ? image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : image
            if let d = jpeg(small, quality: sp.quality) {
                publish(d, at: now)
            }
        }
    }

    private func jpeg(_ image: CIImage, quality: CGFloat) -> Data? {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let key = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        return ci.jpegRepresentation(of: image, colorSpace: space, options: [key: quality])
    }

    private func publish(_ d: Data, at time: CFAbsoluteTime) {
        lock.lock()
        frame = d
        frameNo += 1
        lastEncoded = time
        let n = frameNo
        let ws = Array(waiters.values)
        waiters.removeAll()
        lock.unlock()
        for w in ws { w(n, d) }
    }

    private func deliverPhoto(_ d: Data?) {
        lock.lock()
        let ws = photoWaiters
        photoWaiters.removeAll()
        lock.unlock()
        for w in ws { w(d) }
    }

    /// Hands over the next frame newer than `after`, waiting up to 1.5 seconds for it.
    func nextFrame(after: Int, completion: @escaping (Int, Data?) -> Void) {
        lock.lock()
        lastDemand = CFAbsoluteTimeGetCurrent()
        if !_running {
            lock.unlock()
            completion(0, nil)
            return
        }
        if frameNo > after, let f = frame {
            let n = frameNo
            lock.unlock()
            completion(n, f)
            return
        }
        waiterID += 1
        let id = waiterID
        waiters[id] = completion
        lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            let w = self.waiters.removeValue(forKey: id)
            let n = self.frameNo
            let f = self.frame
            self.lock.unlock()
            w?(n, f)
        }
    }

    /// A full-size photo from the next camera frame.
    func photo(completion: @escaping (Data?) -> Void) {
        lock.lock()
        let isOn = _running
        if isOn { photoWaiters.append(completion) }
        lastDemand = CFAbsoluteTimeGetCurrent()
        lock.unlock()
        if !isOn { completion(nil); return }
        if demo {
            videoQueue.async { self.deliverPhoto(self.drawDemo(size: self.demoSize(), quality: 0.93)) }
            return
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.deliverPhoto(nil)
        }
    }

    // MARK: demo frames

    private func startDemo() {
        demoTimer?.cancel()
        lock.lock(); _running = true; lock.unlock()
        let t = DispatchSource.makeTimerSource(queue: videoQueue)
        t.schedule(deadline: .now(), repeating: 1.0 / 10.0)
        t.setEventHandler { [weak self] in
            guard let self = self else { return }
            let now = CFAbsoluteTimeGetCurrent()
            self.lock.lock()
            let want = now - self.lastDemand < 4 || self.frame == nil
            self.lock.unlock()
            if want, let d = self.drawDemo(size: self.demoSize(), quality: CamEngine.spec(self.level).quality) {
                self.publish(d, at: now)
            }
        }
        demoTimer = t
        t.resume()
    }

    private func demoSize() -> CGSize {
        let short = CGFloat(level)
        return CGSize(width: short, height: (short * 16 / 9).rounded())
    }

    private func drawDemo(size: CGSize, quality: CGFloat) -> Data? {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let isFront = front
        let isTorch = torch
        let img = UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            let c = ctx.cgContext
            let top = isFront ? UIColor(red: 0.27, green: 0.12, blue: 0.40, alpha: 1) : UIColor(red: 0.10, green: 0.22, blue: 0.35, alpha: 1)
            let bottom = isTorch ? UIColor(red: 0.95, green: 0.85, blue: 0.55, alpha: 1) : UIColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1)
            let colors = [top.cgColor, bottom.cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            let t = CFAbsoluteTimeGetCurrent()
            let r = size.width * 0.12
            let x = size.width / 2 + CGFloat(cos(t)) * size.width * 0.3
            let y = size.height / 2 + CGFloat(sin(t * 1.3)) * size.height * 0.25
            c.setFillColor(UIColor(red: 0.69, green: 0.16, blue: 0.78, alpha: 0.9).cgColor)
            c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            let df = DateFormatter()
            df.dateFormat = "HH:mm:ss"
            let label = "ZaCam  " + (isFront ? "FRONT" : "BACK") + "\n" + df.string(from: Date())
            let p = NSMutableParagraphStyle()
            p.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: size.width * 0.08, weight: .bold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: p,
            ]
            (label as NSString).draw(in: CGRect(x: 0, y: size.height * 0.1, width: size.width, height: size.width * 0.3), withAttributes: attrs)
        }
        return img.jpegData(compressionQuality: quality)
    }
}
