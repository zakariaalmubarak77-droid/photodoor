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

    /// Drawn test frames instead of the real camera (simulator and automatic tests).
    var demo = false
    private var demoTimer: DispatchSourceTimer?

    /// Called on the main queue whenever running / camera / torch changes.
    var onState: (() -> Void)?

    var running: Bool { lock.lock(); defer { lock.unlock() }; return _running }
    var front: Bool { lock.lock(); defer { lock.unlock() }; return _front }
    var torch: Bool { lock.lock(); defer { lock.unlock() }; return _torch }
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
        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        } else {
            session.sessionPreset = .high
        }
        if let old = input { session.removeInput(old) }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            input = newInput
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
        // 15 frames a second is plenty for watching and saves battery.
        if (try? device.lockForConfiguration()) != nil {
            let fifteen = CMTime(value: 1, timescale: 15)
            let ok = device.activeFormat.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 15 && $0.maxFrameRate >= 15 }
            if ok {
                device.activeVideoMinFrameDuration = fifteen
                device.activeVideoMaxFrameDuration = fifteen
            }
            device.unlockForConfiguration()
        }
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
        let wantPhoto = !photoWaiters.isEmpty
        let wantFrame = (now - lastDemand < 4) && (now - lastEncoded >= 1.0 / 12.0)
        lock.unlock()
        if !wantPhoto && !wantFrame { return }
        let image = CIImage(cvPixelBuffer: pb)
        if wantPhoto {
            deliverPhoto(jpeg(image, quality: 0.9))
        }
        if wantFrame {
            let longSide = max(image.extent.width, image.extent.height)
            let scale = min(1, 1280 / max(longSide, 1))
            let small = scale < 1 ? image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : image
            if let d = jpeg(small, quality: 0.55) {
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
            videoQueue.async { self.deliverPhoto(self.drawDemo(size: CGSize(width: 1080, height: 1920), quality: 0.9)) }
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
            if want, let d = self.drawDemo(size: CGSize(width: 720, height: 1280), quality: 0.6) {
                self.publish(d, at: now)
            }
        }
        demoTimer = t
        t.resume()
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
