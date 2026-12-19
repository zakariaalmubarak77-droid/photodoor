import SwiftUI
import Photos
import UIKit

@main
struct PhotoDoorApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

func localIP() -> String {
    var result = ""
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "" }
    var ptr: UnsafeMutablePointer<ifaddrs>? = first
    while let cur = ptr {
        let ifa = cur.pointee
        if let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET), String(cString: ifa.ifa_name) == "en0" {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result = String(cString: host)
            }
        }
        ptr = ifa.ifa_next
    }
    freeifaddrs(first)
    return result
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

struct ContentView: View {
    @StateObject private var model = Model()
    @Environment(\.scenePhase) private var phase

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
        .onAppear { model.boot() }
        .onChange(of: phase) { newPhase in
            if newPhase == .active { model.boot() }
        }
    }
}
