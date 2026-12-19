import AVFoundation

/// Keeps the app running in the background by playing an inaudible audio loop.
final class KeepAlive {
    static let shared = KeepAlive()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var configured = false
    private var wanted = false

    private var format: AVAudioFormat {
        return AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    }

    func start() {
        wanted = true
        resume()
    }

    /// Stops the silent loop, so the app sleeps normally in the background.
    func stop() {
        wanted = false
        player.stop()
        if engine.isRunning { engine.stop() }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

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
            nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.resume() }
            }
            nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.resume() }
            }
            nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.resume() }
            }
        }
        play()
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
