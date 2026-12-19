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

struct RootView: View {
    @StateObject private var model = Model()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView {
            LibraryView()
                .tabItem { Label("تعديل", systemImage: "wand.and.stars") }
            ContentView()
                .tabItem { Label("اللابتوب", systemImage: "laptopcomputer") }
        }
        .environmentObject(model)
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .onAppear { model.boot() }
        .onChange(of: phase) { newPhase in
            if newPhase == .active { model.boot() }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: Model

    private var clock: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "HH:mm"
        return f.string(from: model.now)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                Text(clock)
                    .font(.system(size: 96, weight: .thin, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.5)
                Spacer()
                VStack(spacing: 8) {
                    Text("افتح هذا العنوان في متصفح اللابتوب")
                        .font(.footnote).foregroundColor(.gray)
                    Text(model.ip.isEmpty ? "لا يوجد واي فاي" : "http://\(model.ip):\(String(PhotoServer.shared.port))")
                        .font(.system(size: 22, weight: .semibold, design: .monospaced))
                        .foregroundColor(.green)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text("الرمز: \(PhotoServer.shared.pin)")
                        .font(.system(size: 22, weight: .semibold, design: .monospaced))
                        .foregroundColor(.yellow)
                    Text(model.photoStatus).font(.footnote).foregroundColor(.gray)
                    Text("الطلبات: \(String(model.hits))").font(.footnote).foregroundColor(.gray)
                    Toggle("إبقاء الشاشة مفتوحة", isOn: $model.keepScreenOn)
                        .foregroundColor(.white)
                        .padding(.horizontal, 40)
                }
                .padding(.bottom, 30)
            }
            .padding()
        }
    }
}
