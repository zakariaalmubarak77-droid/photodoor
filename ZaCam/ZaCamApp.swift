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

/// What the screen shows while the camera records underneath.
enum Cover: String, CaseIterable {
    case black, battery, clock, picture, game, web
}

final class CamModel: ObservableObject {
    static let shared = CamModel()
    let rec = Recorder.shared

    @Published var screen: CamScreen = .setup
    @Published var recording = false
    @Published var front = false
    @Published var quality = 2160
    @Published var fps = 30
    @Published var denied = false
    @Published var failed = false
    @Published var saving = false
    @Published var elapsed = 0
    @Published var coverImage: UIImage?
    @Published var cover: Cover = .black
    @Published var gameKind: GameKind = .bubbles
    @Published var pin: String = UserDefaults.standard.string(forKey: "zacamPin") ?? ""
    @Published var askingPin = false          // the stop code pad is up
    @Published var liveOn = UserDefaults.standard.bool(forKey: "zacamLive")   // watch the camera live from a second phone
    @Published var motionOn = UserDefaults.standard.bool(forKey: "zacamMotion") // record only while something moves / the light changes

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
        front = rec.front; quality = rec.quality; fps = rec.fps
        if quality == 2160 && fps > 60 { fps = 60; rec.setFps(60) }   // 4K is 30/60 only
        if let d = try? Data(contentsOf: coverURL), let img = UIImage(data: d) { coverImage = img }
        cover = Cover(rawValue: UserDefaults.standard.string(forKey: "zacamCover") ?? "") ?? .black
        if cover == .picture && coverImage == nil { cover = .black }
        gameKind = GameKind(rawValue: UserDefaults.standard.integer(forKey: "zacamGameKind")) ?? .bubbles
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
                    if ok, self.liveOn { self.rec.setLive(true) }
                    if ok, self.motionOn { self.rec.setMotion(true) }
                }
            }
        case "setup":   rec.prepare { _ in }
        case "denied":  denied = true
        case "cover":   showShot(.black)
        case "battery": showShot(.battery)
        case "clock":   showShot(.clock)
        case "image":
            if coverImage == nil { coverImage = CamModel.demoCover() }
            showShot(.picture)
        case "game":    gameKind = .bubbles; showShot(.game)
        case "g2048":   gameKind = .numbers; Numbers2048.shared.restart(); showShot(.game)
        case "web":     showShot(.web)
        case "live":    liveOn = true; rec.prepare { _ in }
        case "motion":  motionOn = true; rec.prepare { _ in }
        case "pin":     pin = "1234"; showShot(.black); askingPin = true
        case "controls": screen = .controls; recording = true; elapsed = 73
        case "saved":   screen = .saved
        default: break
        }
    }

    private func showShot(_ c: Cover) { cover = c; screen = .cover; recording = true }

    // MARK: setup actions

    func flip() { rec.switchCamera(); front = rec.front }
    func setQuality(_ q: Int) {
        rec.setQuality(q); quality = q
        if !fpsOptions.contains(fps) { setFps(60) }   // 4K tops out at 60
    }
    func setFps(_ f: Int) { rec.setFps(f); fps = f }
    /// Frame rates the chosen resolution supports (4K: 30/60; 1080p & 720p also 120/240 slow-motion).
    var fpsOptions: [Int] { quality == 2160 ? [30, 60] : [30, 60, 120, 240] }

    func setCover(_ c: Cover) {
        cover = c
        UserDefaults.standard.set(c.rawValue, forKey: "zacamCover")
    }

    func setGameKind(_ k: GameKind) {
        gameKind = k
        UserDefaults.standard.set(k.rawValue, forKey: "zacamGameKind")
    }

    func pickedCover(_ img: UIImage?) {
        if let img = img {
            coverImage = img
            if let d = img.jpegData(compressionQuality: 0.85) { try? d.write(to: coverURL) }
            setCover(.picture)
        } else {
            coverImage = nil
            try? FileManager.default.removeItem(at: coverURL)
            if cover == .picture { setCover(.black) }
        }
    }

    func setPin(_ p: String) {
        pin = p
        UserDefaults.standard.set(p, forKey: "zacamPin")
    }

    func setMotion(_ on: Bool) {
        motionOn = on
        UserDefaults.standard.set(on, forKey: "zacamMotion")
        rec.setMotion(on)
    }

    func setLive(_ on: Bool) {
        liveOn = on
        UserDefaults.standard.set(on, forKey: "zacamLive")
        rec.setLive(on)
    }

    /// The address to open on the second phone, e.g. "http://192.168.1.5:8081". Empty when not on Wi-Fi.
    var liveAddress: String { LiveServer.shared.address }

    // MARK: recording

    func startRecording() {
        denied = false; failed = false
        rec.onStarted = { [weak self] began in
            guard let self = self else { return }
            if began {
                self.recording = true
                self.elapsed = 0
                self.screen = .cover
                self.applyScreen()
                if self.liveOn {
                    LiveServer.shared.pin = self.pin
                    LiveServer.shared.streaming = true
                    LiveServer.shared.start()
                }
                self.timer?.invalidate()
                self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in if self.recording { self.elapsed += 1 } }
            } else {
                self.recording = false
                self.screen = .setup
                self.failed = true
                LiveServer.shared.streaming = false
                LiveServer.shared.stop()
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

    // MARK: game input (from the gesture layer — never reveals the camera)

    func gameTap(_ p: CGPoint) {
        guard recording, screen == .cover, cover == .game else { return }
        if gameKind == .numbers { if Numbers2048.shared.over { Numbers2048.shared.restart() } }
        else { BubbleGame.shared.touch(p) }
    }

    func gameSwipe(_ d: SwipeDir) {
        guard recording, screen == .cover, cover == .game, gameKind == .numbers else { return }
        Numbers2048.shared.swipe(d)
    }

    // MARK: stop (guarded by the code)

    /// The 3-finger triple tap. With a code set, ask for it first — so no one but the owner can stop the recording.
    func requestStop() {
        guard recording || rec.demo else { return }
        if pin.isEmpty || rec.demo { stopSaveClose(); return }
        askingPin = true
        applyScreen()        // lift the black screen so the code pad is visible
    }

    func confirmStop() { askingPin = false; stopSaveClose() }
    func cancelStop() { askingPin = false; applyScreen() }

    private func stopSaveClose() {
        guard recording || rec.demo else { return }
        timer?.invalidate()
        recording = false
        saving = true
        LiveServer.shared.streaming = false
        LiveServer.shared.stop()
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { exit(0) }
        } else {
            screen = .setup
            if !ok { failed = true }
        }
    }

    // MARK: screen cover

    private func applyScreen() {
        // Only the pure black cover dims the screen to 0; a disguise or game stays visible. The code pad lifts the black.
        let black = recording && screen == .cover && cover == .black && !askingPin && shot == nil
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
        case .background: restoreBrightness()
        case .inactive:   restoreBrightness()
        case .active:     applyScreen()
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
        .statusBarHidden(m.recording && m.screen == .cover && m.cover != .web)
        .persistentSystemOverlays(m.recording && m.screen == .cover && m.cover != .web ? .hidden : .automatic)
        .overlay(
            // Stop + game input. The browser carries its own stop gesture, and the code pad takes over when it is up.
            Group {
                if m.recording && m.cover != .web && !m.askingPin {
                    GestureLayer(onStop: { m.requestStop() }, onTap: { m.gameTap($0) }, onSwipe: { m.gameSwipe($0) })
                        .ignoresSafeArea()
                }
            }
        )
        .overlay(
            Group {
                if m.askingPin {
                    PinPad(mode: .verify, correct: m.pin, onOK: { m.confirmStop() }, onCancel: { m.cancelStop() })
                }
            }
        )
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Cover dispatch

struct CoverView: View {
    @EnvironmentObject var m: CamModel
    var body: some View {
        ZStack {
            switch m.cover {
            case .web:     BrowseView()
            case .game:    GameView()
            case .clock:   ClockDisguise()
            case .battery: BatteryDisguise()
            case .picture:
                if let img = m.coverImage {
                    Image(uiImage: img).resizable().scaledToFill().ignoresSafeArea()
                } else { Color.black.ignoresSafeArea() }
            case .black:   Color.black.ignoresSafeArea()
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Disguises

/// Looks like a phone that ran out of battery / sitting idle on charge.
struct BatteryDisguise: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).stroke(Color(white: 0.5), lineWidth: 5)
                        .frame(width: 120, height: 56)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(red: 0.9, green: 0.2, blue: 0.2))
                        .frame(width: 16, height: 30).offset(x: -46)
                    Capsule().fill(Color(white: 0.5)).frame(width: 6, height: 20).offset(x: 66)
                }
                Image(systemName: "bolt.fill").font(.system(size: 30)).foregroundColor(Color(white: 0.55))
                Text("١٪").font(.system(size: 20, weight: .semibold)).foregroundColor(Color(white: 0.5))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Looks like a nightstand / StandBy clock.
struct ClockDisguise: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { ctx in
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 8) {
                    Text(timeStr(ctx.date)).font(.system(size: 92, weight: .thin).monospacedDigit())
                        .foregroundColor(Color(white: 0.9))
                    Text(dateStr(ctx.date)).font(.system(size: 22, weight: .regular))
                        .foregroundColor(Color(white: 0.55))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
    func timeStr(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d) }
    func dateStr(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ar"); f.dateFormat = "EEEE، d MMMM"; return f.string(from: d)
    }
}

// MARK: - Code pad

struct PinPad: View {
    enum Mode { case verify, setNew }
    let mode: Mode
    var correct: String = ""
    var onOK: () -> Void = {}
    var onCancel: () -> Void = {}
    var onSet: (String) -> Void = { _ in }

    @State private var entry = ""
    @State private var wrong = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.96).ignoresSafeArea()
            VStack(spacing: 26) {
                Text(mode == .verify ? "أدخل الرمز للإيقاف" : "اختر رمزًا من ٤ أرقام")
                    .font(.system(size: 20, weight: .bold)).foregroundColor(.white)

                HStack(spacing: 18) {
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(i < entry.count ? zaccent : Color(white: 0.25))
                            .frame(width: 18, height: 18)
                    }
                }
                .modifier(Shake(animatableData: wrong ? 1 : 0))

                VStack(spacing: 16) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: 22) {
                            ForEach(1..<4, id: \.self) { col in key("\(row * 3 + col)") }
                        }
                    }
                    HStack(spacing: 22) {
                        Button(action: onCancel) { Text("إلغاء").font(.system(size: 17)).foregroundColor(Color(white: 0.7)).frame(width: 78, height: 78) }
                        key("0")
                        Button(action: { if !entry.isEmpty { entry.removeLast() } }) {
                            Image(systemName: "delete.left").font(.system(size: 24)).foregroundColor(.white).frame(width: 78, height: 78)
                        }
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    func key(_ d: String) -> some View {
        Button {
            guard entry.count < 4 else { return }
            entry += d
            if entry.count == 4 { submit() }
        } label: {
            Text(d).font(.system(size: 32, weight: .semibold)).foregroundColor(.white)
                .frame(width: 78, height: 78)
                .background(Circle().fill(Color(white: 0.16)))
        }
    }

    func submit() {
        if mode == .setNew { onSet(entry); return }
        if entry == correct { onOK() }
        else {
            withAnimation(.default) { wrong = true }
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { entry = ""; wrong = false }
        }
    }
}

struct Shake: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: sin(animatableData * .pi * 4) * 10, y: 0))
    }
}

// MARK: - Setup

struct SetupView: View {
    @EnvironmentObject var m: CamModel
    @State private var showPicker = false
    @State private var showSetPin = false

    let tiles: [(Cover, String, String)] = [
        (.black, "شاشة سوداء", "moon.fill"),
        (.battery, "بطارية فاضية", "battery.25"),
        (.clock, "ساعة", "clock.fill"),
        (.picture, "صورة", "photo.fill"),
        (.game, "لعبة", "gamecontroller.fill"),
        (.web, "تصفّح", "safari.fill")
    ]
    let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack {
                    Image(systemName: "video.fill").foregroundColor(zaccent)
                    Text("ZaCam").font(.system(size: 22, weight: .bold)).foregroundColor(.white)
                    Spacer()
                }

                Picker("", selection: Binding(get: { m.front }, set: { _ in m.flip() })) {
                    Text("الخلفية").tag(false); Text("الأمامية").tag(true)
                }.pickerStyle(.segmented)

                Picker("", selection: Binding(get: { m.quality }, set: { m.setQuality($0) })) {
                    Text("4K").tag(2160); Text("1080p").tag(1080); Text("720p").tag(720)
                }.pickerStyle(.segmented)

                Picker("", selection: Binding(get: { m.fps }, set: { m.setFps($0) })) {
                    ForEach(m.fpsOptions, id: \.self) { f in
                        Text(f >= 120 ? "\(f)‏ بطيء" : "\(f) إطار").tag(f)
                    }
                }.pickerStyle(.segmented)

                Text("ايش يظهر على الشاشة وهو يسجّل").font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(white: 0.75)).frame(maxWidth: .infinity, alignment: .trailing)

                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(tiles.indices, id: \.self) { i in
                        tile(tiles[i].0, tiles[i].1, tiles[i].2)
                    }
                }

                if m.cover == .game {
                    Picker("", selection: Binding(get: { m.gameKind }, set: { m.setGameKind($0) })) {
                        Text("فقاعات").tag(GameKind.bubbles); Text("أرقام ٢٠٤٨").tag(GameKind.numbers)
                    }.pickerStyle(.segmented)
                }

                pinRow
                motionRow
                liveRow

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

                Text("اللمس العادي ما يطلّع الفيديو أبداً. اضغط ٣ أصابع ٣ مرات ليوقف، يحفظ، ويسكّر.")
                    .font(.system(size: 13)).foregroundColor(Color(white: 0.7)).multilineTextAlignment(.center)
            }
            .padding(20)
        }
        .background(Color.black.opacity(0.55).ignoresSafeArea())
        .sheet(isPresented: $showPicker) { CoverPicker { img in m.pickedCover(img) } }
        .sheet(isPresented: $showSetPin) {
            PinPad(mode: .setNew, onCancel: { showSetPin = false }, onSet: { m.setPin($0); showSetPin = false })
                .preferredColorScheme(.dark)
        }
    }

    func tile(_ c: Cover, _ title: String, _ icon: String) -> some View {
        let on = m.cover == c
        return Button {
            if c == .picture { showPicker = true } else { m.setCover(c) }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 24))
                Text(title).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity).frame(height: 84)
            .background(RoundedRectangle(cornerRadius: 16).fill(on ? zaccent.opacity(0.9) : Color(white: 0.15)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Color.white.opacity(0.5) : .clear, lineWidth: 1.5))
        }
    }

    var pinRow: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: m.pin.isEmpty ? "lock.open.fill" : "lock.fill").foregroundColor(m.pin.isEmpty ? Color(white: 0.6) : zaccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("قفل بكود").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Text(m.pin.isEmpty ? "بدون قفل" : "مفعّل — لازم الرمز للإيقاف").font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                }
                Spacer()
                Button(m.pin.isEmpty ? "تفعيل" : "تغيير") { showSetPin = true }
                    .font(.system(size: 14, weight: .semibold)).foregroundColor(zaccent)
                if !m.pin.isEmpty {
                    Button("إزالة") { m.setPin("") }.font(.system(size: 14)).foregroundColor(Color(white: 0.6))
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.12)))
            if !m.pin.isEmpty {
                Text("اللي يمسك جوالك ما يقدر يوقف التسجيل إلا بالرمز.")
                    .font(.system(size: 12)).foregroundColor(Color(white: 0.55)).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    var motionRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "sensor.tag.radiowaves.forward").foregroundColor(m.motionOn ? zaccent : Color(white: 0.6))
            VStack(alignment: .leading, spacing: 2) {
                Text("سجّل على الحركة بس").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                Text("يصوّر لما يتحرّك شي أو يتغيّر الضوء، ويوقف بعد ٥ دقايق هدوء").font(.system(size: 12)).foregroundColor(Color(white: 0.6))
            }
            Spacer()
            Toggle("", isOn: Binding(get: { m.motionOn }, set: { m.setMotion($0) })).labelsHidden().tint(zaccent)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.12)))
    }

    var liveRow: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "wifi").foregroundColor(m.liveOn ? zaccent : Color(white: 0.6))
                VStack(alignment: .leading, spacing: 2) {
                    Text("بث مباشر للجوال الثاني").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Text("شوف الكاميرا وتحكّم بالزوم من جوال ثاني").font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                }
                Spacer()
                Toggle("", isOn: Binding(get: { m.liveOn }, set: { m.setLive($0) })).labelsHidden().tint(zaccent)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.12)))
            if m.liveOn {
                let addr = m.liveAddress
                VStack(alignment: .trailing, spacing: 3) {
                    Text("على نفس الواي فاي، افتح بالجوال الثاني:").font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                    Text(addr.isEmpty ? "صِل الواي فاي أول" : "\(addr)/\(m.pin.isEmpty ? "" : "?k=\(m.pin)")")
                        .font(.system(size: 15, weight: .bold).monospaced()).foregroundColor(zaccent)
                        .environment(\.layoutDirection, .leftToRight)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

// MARK: - Controls / Saved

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

/// Full-screen gesture layer. Three fingers tapped three times fires `onStop`; a single finger taps (`onTap`) or
/// swipes (`onSwipe`) for the games. No touch ever reaches the camera — it is covered completely.
struct GestureLayer: UIViewRepresentable {
    var onStop: () -> Void = {}
    var onTap: (CGPoint) -> Void = { _ in }
    var onSwipe: (SwipeDir) -> Void = { _ in }

    func makeCoordinator() -> C { C(onStop) }
    func makeUIView(context: Context) -> TouchView {
        let v = TouchView()
        v.backgroundColor = .clear
        v.isMultipleTouchEnabled = true
        v.onTap = onTap
        v.onSwipe = onSwipe
        let g = UITapGestureRecognizer(target: context.coordinator, action: #selector(C.fire))
        g.numberOfTapsRequired = 3
        g.numberOfTouchesRequired = 3
        v.addGestureRecognizer(g)
        return v
    }
    func updateUIView(_ v: TouchView, context: Context) { v.onTap = onTap; v.onSwipe = onSwipe }

    final class C: NSObject { let a: () -> Void; init(_ a: @escaping () -> Void) { self.a = a }; @objc func fire() { a() } }

    final class TouchView: UIView {
        var onTap: (CGPoint) -> Void = { _ in }
        var onSwipe: (SwipeDir) -> Void = { _ in }
        private var start: CGPoint?
        private var single = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if (event?.allTouches?.count ?? 1) > 1 { single = false; start = nil; return }
            if let t = touches.first { start = t.location(in: nil); single = true }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            defer { single = false; start = nil }
            guard single, let s = start, let t = touches.first else { return }
            let e = t.location(in: nil)
            let dx = e.x - s.x, dy = e.y - s.y
            if max(abs(dx), abs(dy)) > 28 {
                let dir: SwipeDir = abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)
                onSwipe(dir)
            } else {
                onTap(s)
            }
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { single = false; start = nil }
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
