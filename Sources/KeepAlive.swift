import AVFoundation

/// Keeps the app running in the background by playing an inaudible audio loop.
/// Hardened (v16.1) to recover on its own after an interruption — a phone call,
/// another app's sound, or a heavy transfer — so background sharing survives
/// without the owner having to re-open the app. A small watchdog re-asserts the
/// loop every few seconds while the app is still alive.
final class Awaken {
    static let shared = Awaken()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var configured = false
    private var wanted = false
    private var watchdog: Timer?
    /// When the current background-alive stretch began. The loop turns itself off
    /// once this is more than `maxAliveHours` ago, so a phone left running
    /// remotely stops draining its battery; opening the app starts a fresh stretch.
    private var startedAt: Date?
    private var expired = false
    private let maxAliveHours: Double = 24

    private var format: AVAudioFormat {
        return AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    }

    func start() {
        if expired { return }   // stay asleep until the app is opened again
        if startedAt == nil { startedAt = Date() }
        wanted = true
        resume()
        startWatchdog()
    }

    /// Called when the app is opened or brought to the foreground: clears any
    /// expiry and begins a fresh 24-hour stretch.
    func wake() {
        expired = false
        startedAt = Date()
    }

    /// Stops the silent loop, so the app sleeps normally in the background.
    func stop() {
        wanted = false
        watchdog?.invalidate()
        watchdog = nil
        player.stop()
        if engine.isRunning { engine.stop() }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// Re-asserts the audio session + engine. Safe to call repeatedly.
    private func resume() {
        if !wanted { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        if !configured {
            configured = true
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            let nc = NotificationCenter.default
            nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                self?.onInterruption(note)
            }
            nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
                self?.retryResume()
            }
            nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                self?.retryResume()
            }
        }
        play()
    }

    /// When an interruption (a call, another app taking audio) ends, come back.
    private func onInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .ended { retryResume() }
    }

    /// Try to come back, with a few spaced retries in case the first attempt fails
    /// (e.g. the interruption has not fully cleared yet).
    private func retryResume() {
        for delay in [0.3, 1.5, 4.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, self.wanted, !self.engine.isRunning else { return }
                self.resume()
            }
        }
    }

    /// While the app is alive (foreground, or background with the loop playing),
    /// check every few seconds that the loop is still running and restart it if not.
    private func startWatchdog() {
        if watchdog != nil { return }
        watchdog = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self = self, self.wanted else { return }
            if let s = self.startedAt, Date().timeIntervalSince(s) >= self.maxAliveHours * 3600 {
                self.expire()
                return
            }
            if !self.engine.isRunning { self.resume() }
        }
    }

    /// After 24 hours with no one opening the app, turn the loop off on its own.
    /// The app then sleeps normally and stops using the battery; it resumes only
    /// when someone opens it again (which calls `wake()`).
    private func expire() {
        expired = true
        startedAt = nil
        stop()
    }

    private func play() {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100) else { return }
        buffer.frameLength = 44100
        if let channels = buffer.floatChannelData {
            for ch in 0..<Int(format.channelCount) {
                for i in 0..<Int(buffer.frameLength) {
                    channels[ch][i] = (i % 2 == 0) ? 0.00001 : -0.00001
                }
            }
        }
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
        guard engine.isRunning else { return }
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        player.play()
    }
}
