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
        PhotoServer.shared.onRequest = { [weak self] in
            DispatchQueue.main.async { self?.hits += 1 }
        }
        PhotoServer.shared.start()
        KeepAlive.shared.start()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.now = Date()
            if Int(Date().timeIntervalSince1970) % 15 == 0 { self?.refresh() }
        }
    }

    func refresh() {
        ip = localIP()
        PhotoServer.shared.start()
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
    @Published var tab = 0
    @Published var editor: EditorRequest?
    @Published var showGenerate = false

    func edit(asset: PHAsset, start: String = "") {
        editor = EditorRequest(asset: asset, image: nil, start: start)
    }

    func edit(image: UIImage, start: String = "") {
        editor = EditorRequest(asset: nil, image: image, start: start)
    }
}

enum Shot {
    /// Used only for automated screenshots on the simulator: `-shot <name>`.
    static let name: String = {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-shot"), i + 1 < a.count { return a[i + 1] }
        return ""
    }()
    static var active: Bool { !name.isEmpty }

    static func sampleImage() -> UIImage {
        let size = CGSize(width: 1200, height: 1500)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { r in
            let c = r.cgContext
            let colors = [UIColor(red: 0.98, green: 0.62, blue: 0.35, alpha: 1).cgColor, UIColor(red: 0.45, green: 0.30, blue: 0.75, alpha: 1).cgColor, UIColor(red: 0.08, green: 0.12, blue: 0.30, alpha: 1).cgColor]
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.55, 1]) {
                c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            UIColor(red: 1, green: 0.93, blue: 0.7, alpha: 1).setFill()
            c.fillEllipse(in: CGRect(x: 760, y: 260, width: 220, height: 220))
            UIColor(red: 0.06, green: 0.08, blue: 0.18, alpha: 1).setFill()
            c.move(to: CGPoint(x: 0, y: 1500))
            c.addLine(to: CGPoint(x: 0, y: 1050))
            c.addLine(to: CGPoint(x: 330, y: 760))
            c.addLine(to: CGPoint(x: 600, y: 1020))
            c.addLine(to: CGPoint(x: 850, y: 820))
            c.addLine(to: CGPoint(x: 1200, y: 1120))
            c.addLine(to: CGPoint(x: 1200, y: 1500))
            c.closePath()
            c.fillPath()
        }
    }
}

struct RootView: View {
    @StateObject private var model = Model()
    @StateObject private var app = AppState()
    @Environment(\.scenePhase) private var phase

    init() {
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor(red: 0.05, green: 0.05, blue: 0.075, alpha: 1)
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor(red: 0.035, green: 0.035, blue: 0.055, alpha: 1)
        nav.titleTextAttributes = [.foregroundColor: UIColor.white]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        nav.shadowColor = .clear
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
    }

    var body: some View {
        TabView(selection: $app.tab) {
            HomeScreen()
                .tabItem { Label("الرئيسية", systemImage: "house.fill") }
                .tag(0)
            LibraryScreen()
                .tabItem { Label("الصور", systemImage: "photo.on.rectangle") }
                .tag(1)
            WorksScreen()
                .tabItem { Label("أعمالي", systemImage: "square.stack.3d.up.fill") }
                .tag(2)
            SettingsScreen()
                .tabItem { Label("الإعدادات", systemImage: "gearshape.fill") }
                .tag(3)
        }
        .tint(Theme.accent2)
        .environmentObject(app)
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .fullScreenCover(item: $app.editor) { req in
            EditorView(request: req)
                .environmentObject(app)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .sheet(isPresented: $app.showGenerate) {
            GenerateScreen()
                .environmentObject(app)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .onAppear {
            if !Shot.active || Shot.name == "library" || Shot.name == "albums" {
                PhotoLib.shared.request()
            }
            if Shot.active {
                runShot()
            } else {
                model.boot()
            }
        }
        .onChange(of: phase) { newPhase in
            if newPhase == .active && !Shot.active { model.boot() }
        }
    }

    private func runShot() {
        let name = Shot.name
        if name == "library" { app.tab = 1 }
        if name == "albums" { app.tab = 1 }
        if name == "works" { app.tab = 2 }
        if name == "settings" { app.tab = 3 }
        if name == "generate" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { app.showGenerate = true }
        }
        if name.hasPrefix("editor") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                let start = name.replacingOccurrences(of: "editor-", with: "panel:")
                app.edit(image: Shot.sampleImage(), start: start)
            }
        }
    }
}
