import SwiftUI
import Photos
import UIKit

@main
struct PhotoDoorApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
    }
}

func localIP() -> String {
    var candidates: [(String, String)] = []
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "" }
    var ptr: UnsafeMutablePointer<ifaddrs>? = first
    while let cur = ptr {
        let ifa = cur.pointee
        ptr = ifa.ifa_next
        guard let sa = ifa.ifa_addr else { continue }
        if Int32(sa.pointee.sa_family) != AF_INET { continue }
        let name = String(cString: ifa.ifa_name)
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let len = socklen_t(MemoryLayout<sockaddr_in>.size)
        if getnameinfo(sa, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) != 0 { continue }
        let ip = String(cString: host)
        if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") || ip.isEmpty { continue }
        candidates.append((name, ip))
    }
    freeifaddrs(first)
    if let wifi = candidates.first(where: { $0.0 == "en0" }) { return wifi.1 }
    if let en = candidates.first(where: { $0.0.hasPrefix("en") }) { return en.1 }
    if let lan = candidates.first(where: { $0.1.hasPrefix("192.168.") || $0.1.hasPrefix("10.") || $0.1.hasPrefix("172.") }) { return lan.1 }
    return ""
}

final class Model: ObservableObject {
    @Published var photoStatus = "…"
    @Published var ip = ""
    @Published var hits = 0
    @Published var now = Date()
    @Published var keepScreenOn = false {
        didSet { UIApplication.shared.isIdleTimerDisabled = keepScreenOn }
    }
    private var timer: Timer?
    private var booted = false

    func boot() {
        if booted { refresh(); return }
        booted = true
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            DispatchQueue.main.async {
                switch status {
                case .authorized: self?.photoStatus = "وصول كامل للصور ✓"
                case .limited: self?.photoStatus = "وصول محدود — اختر: كل الصور"
                case .denied, .restricted: self?.photoStatus = "لا يوجد إذن للصور"
                default: self?.photoStatus = "بانتظار الإذن"
                }
            }
        }
        Hub.shared.onRequest = { [weak self] in
            DispatchQueue.main.async { self?.hits += 1 }
        }
        LaptopShare.prepareName()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.now = Date()
            if Int(Date().timeIntervalSince1970) % 15 == 0 { self?.refresh() }
        }
    }

    func refresh() {
        ip = localIP()
        LaptopShare.apply()
    }
}

/// Showing the phone's photos to the owner's laptop. On from the first launch; the owner can turn it off in Settings.
/// It needs no local-network permission because the server does not use Bonjour.
enum LaptopShare {
    static let key = "laptopShare"
    static let nameKey = "deviceName"

    static var isOn: Bool {
        let d = UserDefaults.standard
        return d.object(forKey: key) == nil ? true : d.bool(forKey: key)
    }

    /// Name shown on the laptop page when choosing between phones.
    static var deviceName: String {
        let n = (UserDefaults.standard.string(forKey: nameKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "iPhone" : n
    }

    /// Call on the main thread once at launch.
    static func prepareName() {
        let d = UserDefaults.standard
        if (d.string(forKey: nameKey) ?? "").isEmpty {
            d.set(UIDevice.current.name, forKey: nameKey)
        }
    }

    static func apply() {
        if Shot.active {
            // The workflow tests the laptop page against the real server with drawn stand-in photos.
            if ProcessInfo.processInfo.arguments.contains("-servertest") {
                Hub.shared.testMode = true
                Hub.shared.start()
            }
            return
        }
        // Home Wi-Fi sharing (the local listener).
        if isOn { Hub.shared.start() } else { Hub.shared.stop() }
        // Internet sharing (the relay), independent of the Wi-Fi toggle.
        if RemoteShare.isOn { Conduit.shared.start() } else { Conduit.shared.stop() }
        // Keep the app awake in the background while either way of sharing is on.
        if isOn || RemoteShare.isOn { Awaken.shared.start() } else { Awaken.shared.stop() }
    }
}

// MARK: - Navigation state

struct EditorRequest: Identifiable {
    let id = UUID()
    var asset: PHAsset?
    var image: UIImage?
    var start: String = ""
}

final class AppState: ObservableObject {
    /// Bottom bar: 0 home, 1 library, 2 AI chat, 3 settings.
    @Published var tab = 0
    /// Tabs at the top of the home screen: 0 photos, 1 AI, 2 draw, 3 my works.
    @Published var homeTab = 0
    @Published var editor: EditorRequest?
    @Published var showPicker = false
    @Published var showNew = false
    @Published var showSearch = false
    @Published var catalog: CatalogSection?
    @Published var showCamera = false
    @Published var showMulti = false
    @Published var collage: CollageInput?
    @Published var notice = ""
    @Published var showNotice = false
    var pickerStart = ""

    func go(_ t: Int) {
        withAnimation(.easeInOut(duration: 0.22)) { tab = t }
    }

    func home(_ t: Int) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            tab = 0
            homeTab = t
        }
    }

    /// Opens the photo picker; the chosen photo opens in the editor at `start`.
    func pick(start: String = "") {
        pickerStart = start
        showPicker = true
    }

    func launch(_ item: Launch) {
        let s = item.start
        if s == "generate" {
            go(2)
        } else if s == "camera" {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                showCamera = true
            } else {
                notice = "الكاميرا غير متوفرة على هذا الجهاز."
                showNotice = true
            }
        } else if s == "collage" {
            showMulti = true
        } else if s.hasPrefix("catalog:") {
            catalog = Catalog.find(String(s.dropFirst(8)))
        } else if s.hasPrefix("canvas:") {
            newCanvas(String(s.dropFirst(7)))
        } else {
            pick(start: s)
        }
    }

    /// code: "<backdrop id>" or "<backdrop id>:<width>x<height>". Opens an empty page in the editor, ready to draw.
    func newCanvas(_ code: String) {
        let parts = code.split(separator: ":")
        guard let first = parts.first, let back = Backdrop.find(String(first)) else { return }
        var size = CGSize(width: 1080, height: 1080)
        if parts.count > 1 {
            let wh = parts[1].split(separator: "x").compactMap { Double($0) }
            if wh.count == 2, wh[0] >= 100, wh[1] >= 100 { size = CGSize(width: wh[0], height: wh[1]) }
        }
        edit(image: back.render(size), start: "panel:draw")
    }

    func edit(asset: PHAsset, start: String = "") {
        editor = EditorRequest(asset: asset, image: nil, start: start)
    }

    func edit(image: UIImage, start: String = "") {
        editor = EditorRequest(asset: nil, image: image, start: start)
    }
}

enum Shot {
    /// Used only for automated screenshots on the simulator: `-shot <name>` (add `-dark` for dark mode).
    static let name: String = {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-shot"), i + 1 < a.count { return a[i + 1] }
        return ""
    }()
    static var active: Bool { !name.isEmpty }
    static var dark: Bool { name.hasSuffix("-dark") }
    static var base: String { dark ? String(name.dropLast(5)) : name }

    static func sampleImage() -> UIImage {
        Art.scene(CGSize(width: 1200, height: 1500), .mountains, nil)
    }
}

struct RootView: View {
    @StateObject private var model = Model()
    @StateObject private var app = AppState()
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = 0
    @State private var active = Shot.active || Activation.isActive

    private var scheme: ColorScheme? {
        if Shot.active { return Shot.dark ? .dark : .light }
        return appearance == 1 ? .light : (appearance == 2 ? .dark : nil)
    }

    var body: some View {
        Group {
            if active {
                mainBody
            } else {
                ActivationView(onDone: { active = true })
            }
        }
    }

    private var mainBody: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            HomeScreen().shown(app.tab == 0)
            LibraryScreen().shown(app.tab == 1)
            ChatScreen().shown(app.tab == 2)
            SettingsScreen().shown(app.tab == 3)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                LinearGradient(stops: [.init(color: Theme.bg.opacity(0), location: 0), .init(color: Theme.bg.opacity(0.92), location: 0.5), .init(color: Theme.bg, location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: app.tab == 0 ? 230 : 160)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            VStack(spacing: 12) {
                Spacer(minLength: 0)
                if app.tab == 0 {
                    StartButton { app.pick() }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                BottomBar()
            }
            .padding(.bottom, 4)
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .tint(Theme.accent)
        .environmentObject(app)
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(scheme)
        .fullScreenCover(item: $app.editor) { req in
            EditorView(request: req)
                .environmentObject(app)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .sheet(isPresented: $app.showPicker) {
            PhotoPickerSheet(title: "اختر صورة", start: app.pickerStart) { asset in
                let start = app.pickerStart
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    app.edit(asset: asset, start: start)
                }
            }
        }
        .sheet(isPresented: $app.showNew) {
            NewSheet().environmentObject(app).sheetStyle()
        }
        .sheet(isPresented: $app.showSearch) {
            SearchSheet().environmentObject(app).sheetStyle()
        }
        .sheet(item: $app.catalog) { section in
            CatalogScreen(section: section).environmentObject(app).sheetStyle()
        }
        .sheet(isPresented: $app.showMulti) {
            MultiPickerSheet(title: "اختر صور الكولاج", maxCount: 6) { images in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    app.collage = CollageInput(images: images)
                }
            }
        }
        .sheet(item: $app.collage) { input in
            CollageScreen(input: input).environmentObject(app).sheetStyle()
        }
        .fullScreenCover(isPresented: $app.showCamera) {
            CameraPicker { image in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.edit(image: image) }
            }
            .ignoresSafeArea()
        }
        .alert("تنبيه", isPresented: $app.showNotice) {
            Button("حسناً", role: .cancel) {}
        } message: {
            Text(app.notice)
        }
        .onAppear {
            if Shot.active {
                runShot()
                LaptopShare.apply()
            } else {
                PhotoLib.shared.request()
                model.boot()
            }
        }
        .onChange(of: phase) { newPhase in
            if newPhase == .active && !Shot.active {
                Awaken.shared.wake()
                model.boot()
                if PhotoLib.shared.access == .granted { PhotoLib.shared.reload() }
            }
        }
    }

    private func runShot() {
        if Works.shared.items.isEmpty {
            let titles = ["إزالة الخلفية", "تعديل", "توليد: Flux 2 Klein", "تحسين الجودة", "تعديل", "خلفية بالكتابة"]
            for (i, t) in titles.enumerated() {
                Works.shared.add(image: Art.sample(i * 5 + 1), title: t, cost: i % 2 == 0 ? 0.011 : 0)
            }
        }
        let name = Shot.base
        func later(_ run: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: run)
        }
        switch name {
        case "home-ai": app.homeTab = 1
        case "home-draw": app.homeTab = 2
        case "works": app.homeTab = 3
        case "canvas": later { app.newCanvas("p0:1080x1350") }
        case "multipick": later { app.showMulti = true }
        case "collage": later { app.collage = CollageInput(images: (0..<5).map { Art.sample($0 * 2) }) }
        case "catalog-bg": later { app.catalog = Catalog.backdrops(0, canvas: false) }
        case "library", "albums": app.tab = 1
        case "generate", "chat": app.tab = 2
        case "picker-ai": later { app.pick(start: "ai:removebg") }
        case "editor-filters": later { app.edit(image: Shot.sampleImage(), start: "filter:CIPhotoEffectNoir") }
        case "settings", "remote": app.tab = 3
        case "new": later { app.showNew = true }
        case "search": later { app.showSearch = true }
        case "catalog": later { app.catalog = Catalog.frames }
        case "picker": later { app.pick() }
        default:
            if name.hasPrefix("editor-") {
                later { app.edit(image: Shot.sampleImage(), start: "panel:" + String(name.dropFirst(7))) }
            } else if name.hasPrefix("start-") {
                later { app.edit(image: Art.scene(CGSize(width: 1200, height: 900), .park, Art.Person()), start: String(name.dropFirst(6))) }
            }
        }
    }
}

private extension View {
    /// Keeps every main screen alive (scroll position, typed text) and fades between them.
    func shown(_ on: Bool) -> some View {
        self
            .opacity(on ? 1 : 0)
            .allowsHitTesting(on)
            .accessibilityHidden(!on)
    }
}

// MARK: - Floating bottom bar

struct StartButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: "plus").font(.system(size: 18, weight: .bold))
                Text("ابدأ بصورة").font(.system(size: 18, weight: .bold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 38)
            .frame(height: 56)
            .background(Theme.accent)
            .clipShape(Capsule())
            .shadow(color: Theme.accent.opacity(0.38), radius: 14, x: 0, y: 7)
        }
        .buttonStyle(PressStyle())
    }
}

struct BottomBar: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        HStack(spacing: 0) {
            item(0, "house", "الرئيسية")
            item(1, "photo.on.rectangle", "صوري")
            Button {
                app.showNew = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 54, height: 54)
                    .background(Theme.accent)
                    .clipShape(Circle())
                    .shadow(color: Theme.accent.opacity(0.4), radius: 9, x: 0, y: 4)
            }
            .buttonStyle(PressStyle())
            .frame(maxWidth: .infinity)
            .accessibilityLabel("جديد")
            item(2, "bubble.left.and.text.bubble.right", "محادثة الذكاء")
            item(3, "gearshape", "الإعدادات")
        }
        .padding(.horizontal, 8)
        .frame(height: 68)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.13), radius: 20, x: 0, y: 8)
        .padding(.horizontal, 22)
    }

    private func item(_ index: Int, _ icon: String, _ label: String) -> some View {
        let on = app.tab == index
        return Button {
            Haptic.pick()
            app.go(index)
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .symbolVariant(on ? .fill : .none)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(on ? Theme.accent : Theme.text.opacity(0.62))
                    .frame(height: 26)
                Circle()
                    .fill(on ? Theme.accent : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
