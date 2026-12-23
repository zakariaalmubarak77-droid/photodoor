import SwiftUI
import AVFoundation
import PhotosUI
import UIKit

let zaccent = Color(red: 0xB1 / 255, green: 0x28 / 255, blue: 0xC7 / 255)

@main
struct ZaCamApp: App {
    @StateObject private var m = CamModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            CamRoot()
                .environmentObject(m)
                .onAppear { m.boot() }
                .onChange(of: phase) { m.phase($0) }
        }
    }
}

enum CamScreen { case setup, cover, controls, saved }

final class CamModel: ObservableObject {
    static let shared = CamModel()
    let rec = Recorder.shared

    @Published var screen: CamScreen = .setup
    @Published var recording = false
    @Published var front = false
    @Published var quality = 2160
    @Published var denied = false
    @Published var failed = false
    @Published var saving = false
    @Published var elapsed = 0
    @Published var coverImage: UIImage?       // chosen picture shown instead of black
    @Published var useImageCover = false
    @Published var useGame = UserDefaults.standard.bool(forKey: "zacamGame")   // play a game instead of black / picture
    @Published var useWeb = UserDefaults.standard.bool(forKey: "zacamWeb")     // browse the web instead of black / picture

    let shot: String?
    private var booted = false
    private var savedBrightness: CGFloat?
    private var timer: Timer?
    private let coverURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("zacam-cover.jpg")

    init() {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-shot"), i + 1 < args.count { shot = args[i + 1] } else { shot = nil }
        #if targetEnvironment(simulator)
        rec.demo = true
        #endif
        if args.contains("-demo") || shot != nil { rec.demo = true }
        front = rec.front; quality = rec.quality
        if let d = try? Data(contentsOf: coverURL), let img = UIImage(data: d) { coverImage = img; if !useGame && !useWeb { useImageCover = true } }
        rec.onSaved = { [weak self] ok in self?.afterSaved(ok) }
    }

    func boot() {
        if booted { return }
        booted = true
        switch shot {
        case nil:
            rec.prepare { ok in
                DispatchQueue.main.async {
                    if !ok, Recorder.permission == .denied || Recorder.permission == .restricted { self.denied = true }
                }
            }
        case "setup":
            rec.prepare { _ in }
        case "denied":
            denied = true
        case "cover":
            useImageCover = false; useGame = false; useWeb = false; screen = .cover; recording = true
        case "image":
            if coverImage == nil { coverImage = CamModel.demoCover() }
            useImageCover = true; useGame = false; useWeb = false; screen = .cover; recording = true
        case "game":
            useGame = true; screen = .cover; recording = true
        case "web":
            useWeb = true; screen = .cover; recording = true
        case "controls":
            screen = .controls; recording = true; elapsed = 73
        case "saved":
            screen = .saved
        default:
            break
        }
    }

    // MARK: setup actions

    func flip() { rec.switchCamera(); front = rec.front }
    func setQuality(_ q: Int) { rec.setQuality(q); quality = q }

    func setGame(_ on: Bool) {
        useGame = on
        if on { useWeb = false; useImageCover = false; UserDefaults.standard.set(false, forKey: "zacamWeb") }
        UserDefaults.standard.set(on, forKey: "zacamGame")
    }

    func setWeb(_ on: Bool) {
        useWeb = on
        if on { useGame = false; useImageCover = false; UserDefaults.standard.set(false, forKey: "zacamGame") }
        UserDefaults.standard.set(on, forKey: "zacamWeb")
    }

    func pickedCover(_ img: UIImage?) {
        useGame = false; useWeb = false
        UserDefaults.standard.set(false, forKey: "zacamGame")
        UserDefaults.standard.set(false, forKey: "zacamWeb")
        coverImage = img
        if let img = img {
            useImageCover = true
            if let d = img.jpegData(compressionQuality: 0.85) { try? d.write(to: coverURL) }
        } else {
            useImageCover = false
            try? FileManager.default.removeItem(at: coverURL)
        }
    }

    // MARK: recording

    func startRecording() {
        denied = false; failed = false
        // What to do once we know whether recording really began.
        rec.onStarted = { [weak self] began in
            guard let self = self else { return }
            if began {
                self.recording = true
                self.elapsed = 0
                self.screen = .cover
                self.applyScreen()
                self.timer?.invalidate()
                self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in if self.recording { self.elapsed += 1 } }
            } else {
                self.recording = false
                self.screen = .setup
                self.failed = true
                self.restoreBrightness()
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
        rec.prepare { [weak self] ok in
            guard let self = self else { return }
            if !ok {
                if Recorder.permission == .denied || Recorder.permission == .restricted { self.denied = true } else { self.failed = true }
                return
            }
            self.rec.start()
        }
    }

    /// A normal touch never shows the camera picture. It only plays the game when the game is the cover.
    func touched(_ p: CGPoint) {
        guard recording, screen == .cover, useGame else { return }  // web has its own gesture; black/picture ignore touches
        BubbleGame.shared.touch(p)
    }

    /// The 3-finger triple tap: stop, save, close.
    func stopSaveClose() {
        guard recording || rec.demo else { return }
        timer?.invalidate()
        recording = false
        saving = true
        restoreBrightness()
        screen = .controls
        rec.stopAndSave()
    }

    private func afterSaved(_ ok: Bool) {
        saving = false
        recording = false
        restoreBrightness()
        if rec.userStopped && ok {
            screen = .saved
            if shot != nil { return }
            // Give the person a moment to see "تم الحفظ", then close the app as asked.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { exit(0) }
        } else {
            // Nothing saved, or an interruption: go back to setup, never close silently.
            screen = .setup
            if !ok { failed = true }
        }
    }

    // MARK: screen cover

    private func applyScreen() {
        let black = recording && screen == .cover && !useImageCover && !useGame && !useWeb && shot == nil
        if black {
            if savedBrightness == nil { savedBrightness = UIScreen.main.brightness }
            UIScreen.main.brightness = 0
            UIApplication.shared.isIdleTimerDisabled = true
        } else {
            restoreBrightness()
            UIApplication.shared.isIdleTimerDisabled = recording
        }
    }

    private func restoreBrightness() {
        if let b = savedBrightness { UIScreen.main.brightness = b; savedBrightness = nil }
    }

    func phase(_ p: ScenePhase) {
        switch p {
        case .background:
            // iOS stops the camera on its own when backgrounded; the recorder's delegate still saves what was captured.
            restoreBrightness()
        case .inactive:
            restoreBrightness()
        case .active:
            applyScreen()
        @unknown default: break
        }
    }

    static func demoCover() -> UIImage {
        let size = CGSize(width: 1080, height: 2160)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            let colors = [UIColor(red: 0.15, green: 0.16, blue: 0.22, alpha: 1).cgColor, UIColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            let p = NSMutableParagraphStyle(); p.alignment = .center
            ("🕐  22:09" as NSString).draw(in: CGRect(x: 0, y: 220, width: size.width, height: 200),
                withAttributes: [.font: UIFont.systemFont(ofSize: 150, weight: .thin), .foregroundColor: UIColor.white, .paragraphStyle: p])
        }
    }
}

// MARK: - Root

struct CamRoot: View {
    @EnvironmentObject var m: CamModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // One preview kept mounted the whole time the camera is alive — removing it mid-recording was cutting the video.
            if m.screen != .saved {
                CameraPreview(session: m.rec.session).ignoresSafeArea()
            }
            switch m.screen {
            case .setup: SetupView()
            case .cover: CoverView()
            case .controls: ControlsView()
            case .saved: SavedView()
            }
        }
        .statusBarHidden(m.recording && m.screen == .cover && !m.useWeb)
        .persistentSystemOverlays(m.recording && m.screen == .cover && !m.useWeb ? .hidden : .automatic)
        .overlay(
            // The 3-finger triple tap works on every screen while recording. Ordinary touches only reach the game.
            Group {
                if m.recording && !m.useWeb {
                    ThreeFingerTap(action: { m.stopSaveClose() }, touch: { m.touched($0) })
                        .ignoresSafeArea()
                }
            }
        )
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Setup

struct SetupView: View {
    @EnvironmentObject var m: CamModel
    @State private var showPicker = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.65), .clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack {
                HStack {
                    Image(systemName: "video.fill").foregroundColor(zaccent)
                    Text("ZaCam").font(.system(size: 22, weight: .bold)).foregroundColor(.white)
                    Spacer()
                }.padding()

                Spacer()

                VStack(spacing: 16) {
                    Picker("", selection: Binding(get: { m.front }, set: { _ in m.flip() })) {
                        Text("الخلفية").tag(false); Text("الأمامية").tag(true)
                    }.pickerStyle(.segmented)

                    Picker("", selection: Binding(get: { m.quality }, set: { m.setQuality($0) })) {
                        Text("4K").tag(2160); Text("1080p").tag(1080); Text("720p").tag(720)
                    }.pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        coverBtn(title: "شاشة سوداء", on: !m.useImageCover && !m.useGame) { m.pickedCover(nil) }
                        coverBtn(title: m.useImageCover ? "تغيير الصورة" : "صورة", on: m.useImageCover && !m.useGame) { showPicker = true }
                        coverBtn(title: "لعبة", on: m.useGame) { m.setGame(true) }
                        coverBtn(title: "تصفّح", on: m.useWeb) { m.setWeb(true) }
                    }

                    if m.denied {
                        Button("إذن الكاميرا مرفوض — افتح الإعدادات") {
                            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                        }.foregroundColor(.red).font(.system(size: 15))
                    } else if m.failed {
                        Text("ما قدر يبدأ التسجيل. جرّب جودة أقل (1080p)، وتأكد إنك سمحت بالكاميرا.")
                            .foregroundColor(.red).font(.system(size: 15)).multilineTextAlignment(.center)
                    }

                    Button(action: { m.startRecording() }) {
                        HStack { Image(systemName: "record.circle.fill"); Text("ابدأ التسجيل") }
                            .font(.system(size: 20, weight: .bold)).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 18)
                            .background(RoundedRectangle(cornerRadius: 20).fill(zaccent))
                    }

                    Text("بعد ما يبدأ: الشاشة تصير سوداء (أو صورتك أو لعبة أو متصفّح).\nاللمس العادي ما يطلّع الفيديو. اضغط ٣ أصابع ٣ مرات ليوقف، يحفظ، ويسكّر.")
                        .font(.system(size: 13)).foregroundColor(Color(white: 0.75)).multilineTextAlignment(.center)
                }.padding(20)
                .background(.ultraThinMaterial.opacity(0.0))
                .padding(.bottom, 10)
            }
        }
        .sheet(isPresented: $showPicker) { CoverPicker { img in m.pickedCover(img) } }
    }

    func coverBtn(title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(on ? zaccent.opacity(0.9) : Color(white: 0.18)))
        }
    }
}

// MARK: - Cover (black or image) while recording

struct CoverView: View {
    @EnvironmentObject var m: CamModel
    var body: some View {
        ZStack {
            if m.useWeb {
                BrowseView()
            } else if m.useGame {
                GameView()
            } else if m.useImageCover, let img = m.coverImage {
                Image(uiImage: img).resizable().scaledToFill().ignoresSafeArea()
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .contentShape(Rectangle())
    }
}
// Covers the preview completely, so the camera keeps recording underneath while the screen looks off.

// MARK: - Controls (after a tap, or while saving)

struct ControlsView: View {
    @EnvironmentObject var m: CamModel
    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.7), .clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack {
                HStack(spacing: 10) {
                    Circle().fill(.red).frame(width: 12, height: 12)
                    Text(m.saving ? "جارٍ الحفظ…" : "يسجّل").font(.system(size: 20, weight: .bold)).foregroundColor(.white)
                    Text(timeStr(m.elapsed)).font(.system(size: 18, weight: .semibold).monospacedDigit()).foregroundColor(.white)
                        .environment(\.layoutDirection, .leftToRight)
                    Spacer()
                }.padding().background(Color.black.opacity(0.3))
                Spacer()
                VStack(spacing: 10) {
                    Text("اضغط ٣ أصابع ٣ مرات ليوقف ويحفظ ويسكّر.").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                }.padding(18).frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.45)).padding(.bottom, 40)
            }
        }
    }
    func timeStr(_ s: Int) -> String { String(format: "%02d:%02d", s / 60, s % 60) }
}

struct SavedView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundColor(zaccent)
            Text("تم الحفظ في الصور").font(.system(size: 22, weight: .bold)).foregroundColor(.white)
            Text("يسكّر التطبيق الآن…").foregroundColor(.gray)
        }
    }
}

// MARK: - helpers

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ v: PreviewUIView, context: Context) {
        if v.previewLayer.session !== session { v.previewLayer.session = session }
    }
    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

/// A full-screen layer: three fingers tapped three times fires `action`; every finger that lands is also reported to `touch`
/// (window coordinates) so the game can be played underneath without any touch revealing the camera.
struct ThreeFingerTap: UIViewRepresentable {
    let action: () -> Void
    var touch: (CGPoint) -> Void = { _ in }
    func makeCoordinator() -> C { C(action) }
    func makeUIView(context: Context) -> TouchView {
        let v = TouchView()
        v.backgroundColor = .clear
        v.isMultipleTouchEnabled = true
        v.onTouch = touch
        let g = UITapGestureRecognizer(target: context.coordinator, action: #selector(C.fire))
        g.numberOfTapsRequired = 3
        g.numberOfTouchesRequired = 3
        v.addGestureRecognizer(g)
        return v
    }
    func updateUIView(_ v: TouchView, context: Context) { v.onTouch = touch }
    final class C: NSObject { let a: () -> Void; init(_ a: @escaping () -> Void) { self.a = a }; @objc func fire() { a() } }
    final class TouchView: UIView {
        var onTouch: (CGPoint) -> Void = { _ in }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for t in touches { onTouch(t.location(in: nil)) }
        }
    }
}

struct CoverPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    func makeCoordinator() -> C { C(done) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var cfg = PHPickerConfiguration(); cfg.filter = .images; cfg.selectionLimit = 1
        let p = PHPickerViewController(configuration: cfg); p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ c: PHPickerViewController, context: Context) {}
    final class C: NSObject, PHPickerViewControllerDelegate {
        let done: (UIImage?) -> Void
        init(_ done: @escaping (UIImage?) -> Void) { self.done = done }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let p = results.first?.itemProvider, p.canLoadObject(ofClass: UIImage.self) else { return }
            p.loadObject(ofClass: UIImage.self) { obj, _ in DispatchQueue.main.async { self.done(obj as? UIImage) } }
        }
    }
}
