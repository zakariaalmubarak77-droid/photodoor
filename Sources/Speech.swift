import Foundation
import Speech
import AVFoundation

// Voice input for the chat: the user taps the mic and speaks (Arabic or English); the words are
// transcribed live into the chat box, then sent to the same AI "brain" that edits/draws. Recording
// briefly takes over the audio session, so we pause the background keep-alive while recording and
// restore it (and sharing) when done.
final class Speech: ObservableObject {
    @Published var recording = false

    private let recognizer: SFSpeechRecognizer? = SFSpeechRecognizer(locale: Locale(identifier: "ar-SA")) ?? SFSpeechRecognizer()
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var onText: ((String) -> Void)?
    private var onError: ((String) -> Void)?

    /// Ask permission (mic + speech) and begin. `text` is called with the live transcript.
    func start(text: @escaping (String) -> Void, error: @escaping (String) -> Void) {
        onText = text
        onError = error
        SFSpeechRecognizer.requestAuthorization { auth in
            AVAudioSession.sharedInstance().requestRecordPermission { micOK in
                DispatchQueue.main.async {
                    guard auth == .authorized else { self.fail("التطبيق يحتاج إذن التعرّف على الكلام."); return }
                    guard micOK else { self.fail("التطبيق يحتاج إذن المايك."); return }
                    guard let rec = self.recognizer, rec.isAvailable else { self.fail("الإدخال الصوتي غير متاح الآن."); return }
                    Awaken.shared.stop()   // free the audio session (the keep-alive uses it)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.begin(rec) }
                }
            }
        }
    }

    func stop() {
        finish(restore: true)
    }

    private func fail(_ m: String) {
        onError?(m)
        finish(restore: true)
    }

    private func begin(_ rec: SFSpeechRecognizer) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            fail("تعذّر تشغيل المايك."); return
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        request = req

        let node = engine.inputNode
        let fmt = node.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0 else { fail("تعذّر تشغيل المايك."); return }
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in
            req.append(buf)
        }
        engine.prepare()
        do { try engine.start() } catch { fail("تعذّر تشغيل المايك."); return }

        recording = true
        task = rec.recognitionTask(with: req) { [weak self] result, err in
            guard let self = self else { return }
            if let r = result {
                let t = r.bestTranscription.formattedString
                DispatchQueue.main.async { self.onText?(t) }
            }
            if err != nil || (result?.isFinal ?? false) {
                self.finish(restore: true)
            }
        }
    }

    private func finish(restore: Bool) {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        DispatchQueue.main.async {
            if self.recording {
                self.recording = false
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                if restore { LaptopShare.apply() }   // bring the keep-alive + sharing back
            }
        }
    }
}
