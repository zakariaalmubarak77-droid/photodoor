import Foundation
import Network
import UIKit

/// Values the server reads from any thread; updated on the main queue.
enum CamStatus {
    private static let lock = NSLock()
    private static var _battery: Int = -1
    private static var _charging = false

    static func update() {
        let d = UIDevice.current
        d.isBatteryMonitoringEnabled = true
        let level = d.batteryLevel < 0 ? -1 : Int((d.batteryLevel * 100).rounded())
        let charging = d.batteryState == .charging || d.batteryState == .full
        lock.lock(); _battery = level; _charging = charging; lock.unlock()
    }

    static var battery: Int { lock.lock(); defer { lock.unlock() }; return _battery }
    static var charging: Bool { lock.lock(); defer { lock.unlock() }; return _charging }
}

/// Small web server on port 8081 for the laptop. No Bonjour on purpose (no local-network question).
final class CamServer {
    static let shared = CamServer()
    let port: UInt16 = 8081
    let pin = "665858"

    /// Commands from the laptop (start, stop, front, back, torch on/off). Runs on the main queue.
    var onCommand: ((String) -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "zacam.server", attributes: .concurrent)
    private let lock = NSLock()

    func start() {
        lock.lock()
        let running = listener != nil
        lock.unlock()
        if running { return }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: nwPort)
            l.newConnectionHandler = { [weak self] conn in
                guard let self = self else { conn.cancel(); return }
                conn.start(queue: self.queue)
                self.read(conn, Data())
            }
            l.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled:
                    guard let self = self else { return }
                    self.lock.lock(); self.listener = nil; self.lock.unlock()
                default:
                    break
                }
            }
            lock.lock(); listener = l; lock.unlock()
            l.start(queue: queue)
        } catch {
            lock.lock(); listener = nil; lock.unlock()
        }
    }

    func stop() {
        lock.lock()
        let l = listener
        listener = nil
        lock.unlock()
        l?.cancel()
    }

    // MARK: request reading

    private func read(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { c.cancel(); return }
            var buf = buffer
            if let d = data { buf.append(d) }
            if let r = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf.subdata(in: buf.startIndex..<r.lowerBound), as: UTF8.self)
                self.handle(c, head)
            } else if isComplete || error != nil || buf.count > 65536 {
                c.cancel()
            } else {
                self.read(c, buf)
            }
        }
    }

    private func handle(_ c: NWConnection, _ head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let first = (lines.first ?? "").components(separatedBy: " ")
        guard first.count >= 2, first[0] == "GET" else {
            sendText(c, status: "405 Method Not Allowed", text: "GET only")
            return
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let idx = line.firstIndex(of: ":") {
                let k = line[line.startIndex..<idx].lowercased()
                let v = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }
        let target = first[1]
        var path = target
        var query: [String: String] = [:]
        if let q = target.firstIndex(of: "?") {
            path = String(target[target.startIndex..<q])
            for pair in target[target.index(after: q)...].components(separatedBy: "&") {
                let kv = pair.components(separatedBy: "=")
                if kv.count == 2 { query[kv[0]] = kv[1].removingPercentEncoding ?? kv[1] }
            }
        }

        if path == "/who" {
            let who: [String: Any] = ["app": "ZaCam", "name": "ZaCam"]
            sendJSON(c, who, extra: ["Access-Control-Allow-Origin: *"])
            return
        }

        // Opening /?k=<pin> logs the browser in (Zajobb opens the page this way).
        if path == "/", let k = query["k"] {
            if k == pin {
                send(c, status: "302 Found", type: "text/plain; charset=utf-8", body: Data("ok".utf8),
                     extra: ["Location: /", "Set-Cookie: zc=\(pin); Path=/; Max-Age=31536000; SameSite=Lax"])
            } else {
                send(c, type: "text/html; charset=utf-8", body: Data(CamWeb.login.utf8))
            }
            return
        }

        let authed = (headers["cookie"] ?? "").contains("zc=\(pin)")
        if !authed {
            if path == "/" {
                send(c, type: "text/html; charset=utf-8", body: Data(CamWeb.login.utf8))
            } else {
                sendText(c, status: "403 Forbidden", text: "forbidden")
            }
            return
        }

        switch path {
        case "/":
            send(c, type: "text/html; charset=utf-8", body: Data(CamWeb.page.utf8))
        case "/status":
            sendJSON(c, status())
        case "/frame":
            let after = Int(query["after"] ?? "0") ?? 0
            CamEngine.shared.nextFrame(after: after) { [weak self] n, data in
                guard let self = self else { c.cancel(); return }
                if let d = data {
                    self.send(c, type: "image/jpeg", body: d, extra: ["X-Frame: \(n)", "Cache-Control: no-store"])
                } else {
                    self.sendText(c, status: "503 Service Unavailable", text: "off")
                }
            }
        case "/photo":
            CamEngine.shared.photo { [weak self] data in
                guard let self = self else { c.cancel(); return }
                if let d = data {
                    self.send(c, type: "image/jpeg", body: d, extra: ["Cache-Control: no-store"])
                } else {
                    self.sendText(c, status: "503 Service Unavailable", text: "off")
                }
            }
        case "/cmd":
            let cmd = query["c"] ?? ""
            let allowed = ["start", "stop", "front", "back", "q2160", "q1080", "q720", "q480"]
            guard allowed.contains(cmd) else {
                sendText(c, status: "400 Bad Request", text: "unknown")
                return
            }
            DispatchQueue.main.async {
                self.onCommand?(cmd)
                // Give the camera a moment to switch before answering with the new state.
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.8) {
                    self.sendJSON(c, self.status())
                }
            }
        default:
            sendText(c, status: "404 Not Found", text: "not found")
        }
    }

    private func status() -> [String: Any] {
        let e = CamEngine.shared
        return [
            "running": e.running,
            "front": e.front,
            "quality": e.level,
            "actual": e.actual,
            "battery": CamStatus.battery,
            "charging": CamStatus.charging,
            "permission": CamEngine.permission.rawValue,
        ]
    }

    // MARK: responses

    private func send(_ c: NWConnection, status: String = "200 OK", type: String, body: Data, extra: [String] = []) {
        var h = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        for e in extra { h += e + "\r\n" }
        h += "\r\n"
        var out = Data(h.utf8)
        out.append(body)
        c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
    }

    private func sendText(_ c: NWConnection, status: String, text: String) {
        send(c, status: status, type: "text/plain; charset=utf-8", body: Data(text.utf8))
    }

    private func sendJSON(_ c: NWConnection, _ obj: [String: Any], extra: [String] = []) {
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [])) ?? Data("{}".utf8)
        send(c, type: "application/json; charset=utf-8", body: data, extra: ["Cache-Control: no-store"] + extra)
    }
}

/// The phone's address on the home Wi-Fi.
func camLocalIP() -> String {
    var address = ""
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "" }
    defer { freeifaddrs(ifaddr) }
    var ptr: UnsafeMutablePointer<ifaddrs>? = first
    while let p = ptr {
        let iface = p.pointee
        if let sa = iface.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
            let name = String(cString: iface.ifa_name)
            if name == "en0" || (address.isEmpty && name.hasPrefix("en")) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                let ip = String(cString: host)
                if name == "en0" { address = ip; break }
                address = ip
            }
        }
        ptr = iface.ifa_next
    }
    return address
}
