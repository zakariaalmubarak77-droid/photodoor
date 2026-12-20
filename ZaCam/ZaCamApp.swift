import SwiftUI
import UIKit
import AVFoundation

private let accent = Color(red: 0xB1 / 255, green: 0x28 / 255, blue: 0xC7 / 255)

@main
struct ZaCamApp: App {
    @StateObject private var model = CamModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            CamRoot()
                .environmentObject(model)
                .onAppear { model.boot() }
                .onChange(of: phase) { p in model.phaseChanged(p) }
        }
    }
}

final class CamModel: ObservableObject {
    static let shared = CamModel()

    @Published var running = false
    @Published var front = false
    @Published var torch = false
    @Published var overlay = false
    @Published var denied = false
    @Published var failed = false
    @Published var watched = false
    @Published var ip = ""

    /// Screenshot mode for the automatic tests: idle, overlay, black.
    let shot: String?
    private var booted = false
    private var wantRunning = false
    private var savedBrightness: CGFloat?
    private var hideWork: DispatchWorkItem?
    private var timer: Timer?

    init() {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-shot"), i + 1 < args.count {
            shot = args[i + 1]
        } else {
            shot = nil
        }
        #if targetEnvironment(simulator)
        CamEngine.shared.demo = true
        #endif
        if args.contains("-demo") || shot != nil { CamEngine.shared.demo = true }
        CamEngine.shared.onState = { [weak self] in self?.refresh() }
        CamServer.shared.onCommand = { [weak self] cmd in self?.command(cmd) }
    }

    func boot() {
        if booted { return }
        booted = true
        CamStatus.update()
        ip = camLocalIP()
        CamServer.shared.start()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            CamStatus.update()
            let w = CamEngine.shared.watched
            if w != self.watched { self.watched = w }
            let a = camLocalIP()
            if a != self.ip { self.ip = a }
        }
        let args = ProcessInfo.processInfo.arguments
        switch shot {
        case "overlay":
            startCamera()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.overlay = true; self.hideWork?.cancel() }
        case "black":
            startCamera()
        case "denied":
            denied = true
        default:
            if args.contains("-demo") && shot == nil { startCamera() }
        }
    }

    func refresh() {
        let e = CamEngine.shared
        running = e.running
        front = e.front
        torch = e.torch
        applyScreen()
    }

    // MARK: actions

    func startCamera() {
        denied = false
        failed = false
        wantRunning = true
        CamEngine.shared.start(front: front) { [weak self] ok in
            guard let self = self else { return }
            if !ok {
                self.wantRunning = false
                let p = CamEngine.permission
                self.denied = p == .denied || p == .restricted
                self.failed = !self.denied
            }
            self.refresh()
            if ok { self.goBlack() }
        }
    }

    func stopCamera() {
        wantRunning = false
        hideWork?.cancel()
        overlay = false
        CamEngine.shared.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        restoreBrightness()
    }

    func flip() {
        front.toggle()
        CamEngine.shared.switchCamera(front: front)
    }

    func command(_ c: String) {
        switch c {
        case "start": if !CamEngine.shared.running { startCamera() }
        case "stop": stopCamera()
        case "front": front = true; CamEngine.shared.switchCamera(front: true)
        case "back": front = false; CamEngine.shared.switchCamera(front: false)
        case "q2160": CamEngine.shared.setLevel(2160)
        case "q1080": CamEngine.shared.setLevel(1080)
        case "q720": CamEngine.shared.setLevel(720)
        case "q480": CamEngine.shared.setLevel(480)
        default: break
        }
    }

    // MARK: black screen

    func goBlack() {
        hideWork?.cancel()
        overlay = false
        UIApplication.shared.isIdleTimerDisabled = true
        applyScreen()
    }

    func showOverlay() {
        overlay = true
        applyScreen()
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self = self, self.running, self.overlay else { return }
            self.goBlack()
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: w)
    }

    private func applyScreen() {
        if running && !overlay && shot == nil {
            if savedBrightness == nil { savedBrightness = UIScreen.main.brightness }
            UIScreen.main.brightness = 0
        } else {
            restoreBrightness()
        }
    }

    private func restoreBrightness() {
        if let b = savedBrightness {
            UIScreen.main.brightness = b
            savedBrightness = nil
        }
    }

    func phaseChanged(_ p: ScenePhase) {
        switch p {
        case .active:
            CamServer.shared.start()
            if wantRunning && !CamEngine.shared.running {
                CamEngine.shared.start(front: front) { [weak self] ok in
                    self?.refresh()
                    if ok { self?.goBlack() }
                }
            } else {
                applyScreen()
            }
        case .inactive:
            restoreBrightness()
        case .background:
            restoreBrightness()
            if CamEngine.shared.running {
                // iOS does not allow the camera in the background; it comes back when the app is opened again.
                CamEngine.shared.stop()
            }
        @unknown default:
            break
        }
    }
}

struct CamRoot: View {
    @EnvironmentObject var m: CamModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if m.running && !m.overlay {
                Color.black
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { m.showOverlay() }
            } else if m.running {
                RunningView()
            } else {
                IdleView()
            }
        }
        .statusBarHidden(m.running && !m.overlay)
        .persistentSystemOverlays(m.running && !m.overlay ? .hidden : .automatic)
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }
}

struct IdleView: View {
    @EnvironmentObject var m: CamModel

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    Circle().fill(accent.opacity(0.18)).frame(width: 120, height: 120)
                    Image(systemName: "video.fill")
                        .font(.system(size: 48, weight: .semibold))
                        .foregroundColor(accent)
                }
                .padding(.top, 40)

                VStack(spacing: 6) {
                    Text("ZaCam").font(.system(size: 34, weight: .bold))
                    Text("كاميرا تشوفها من اللابتوب في البيت")
                        .font(.system(size: 16))
                        .foregroundColor(.gray)
                }

                Picker("الكاميرا", selection: Binding(get: { m.front }, set: { m.front = $0 })) {
                    Text("الخلفية").tag(false)
                    Text("الأمامية").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 30)

                Button(action: { m.startCamera() }) {
                    Text("شغّل الكاميرا")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(RoundedRectangle(cornerRadius: 20).fill(accent))
                }
                .padding(.horizontal, 30)

                if m.denied {
                    VStack(spacing: 10) {
                        Text("إذن الكاميرا مرفوض.\nافتح الإعدادات ← ZaCam ← الكاميرا.")
                            .multilineTextAlignment(.center)
                            .foregroundColor(.red)
                        Button("فتح الإعدادات") {
                            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                        }
                        .foregroundColor(accent)
                    }
                    .padding(.horizontal, 30)
                } else if m.failed {
                    Text("ما قدرت أشغّل الكاميرا. سكّر التطبيق وافتحه مرة ثانية.")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.red)
                        .padding(.horizontal, 30)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Label("بعد التشغيل تصير الشاشة سوداء. المسها لترجع.", systemImage: "moon.fill")
                    Label("خلّ الهاتف على الشاحن، والتطبيق مفتوح.", systemImage: "bolt.fill")
                    Label("على اللابتوب: افتح Zajobb واضغط «الكاميرا».", systemImage: "laptopcomputer")
                    if !m.ip.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("أو افتح هذا العنوان في كروم:")
                                .font(.system(size: 13))
                                .foregroundColor(.gray)
                            Text(verbatim: "http://\(m.ip):8081")
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundColor(Color(white: 0.7))
                                .textSelection(.enabled)
                        }
                    }
                }
                .font(.system(size: 15))
                .foregroundColor(Color(white: 0.85))
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20).fill(Color(white: 0.1)))
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
        }
    }
}

struct RunningView: View {
    @EnvironmentObject var m: CamModel

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            HStack(spacing: 10) {
                Circle().fill(Color.green).frame(width: 12, height: 12)
                Text("الكاميرا شغالة").font(.system(size: 24, weight: .bold))
            }
            Text(m.front ? "الكاميرا الأمامية" : "الكاميرا الخلفية")
                .foregroundColor(.gray)
            if m.watched {
                Label("اللابتوب يشاهد الآن", systemImage: "laptopcomputer")
                    .foregroundColor(accent)
            }
            Spacer()
            VStack(spacing: 12) {
                Button(action: { m.goBlack() }) {
                    Text("شاشة سوداء")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(RoundedRectangle(cornerRadius: 20).fill(accent))
                }
                Button(action: { m.flip(); m.showOverlay() }) {
                    Text("بدّل الكاميرا")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(RoundedRectangle(cornerRadius: 20).fill(Color(white: 0.16)))
                }
                Button(action: { m.stopCamera() }) {
                    Text("إيقاف الكاميرا")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(RoundedRectangle(cornerRadius: 20).fill(Color(white: 0.16)))
                }
            }
            .padding(.horizontal, 30)
            Text("ترجع الشاشة سوداء لحالها بعد ثوانٍ.")
                .font(.system(size: 13))
                .foregroundColor(.gray)
                .padding(.bottom, 30)
        }
    }
}
