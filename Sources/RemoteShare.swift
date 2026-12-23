import Foundation
import SwiftUI

// "صوري خارج البيت": reach this phone's photos from anywhere, through a tiny relay the owner
// hosts for free (see Remote/relay). The phone keeps ONE outgoing WebSocket to the relay; the
// relay forwards each laptop request over it, and this file hands the request to the very same
// PhotoServer handler the home-Wi-Fi server uses, then streams the reply back.
//
// Frame format on the socket (both ways):  [1 byte kind][4 bytes request-id, big-endian][payload]
//   relay -> phone:  'Q' request  = [4 bytes head length][head bytes][body bytes]
//                    'X' cancel   = (no payload)
//   phone -> relay:  'D' data     = raw HTTP response bytes (header + body, possibly in pieces)
//                    'E' end      = (no payload)

enum RemoteShare {
    static let urlKey = "relayURL"
    static let tokenKey = "relayToken"
    static let idKey = "relayDeviceId"
    static let onKey = "relayOn"

    static var relayURL: String {
        get { UserDefaults.standard.string(forKey: urlKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: urlKey) }
    }
    static var token: String {
        get { UserDefaults.standard.string(forKey: tokenKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: tokenKey) }
    }
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: onKey) }
        set { UserDefaults.standard.set(newValue, forKey: onKey) }
    }

    /// A stable id for this phone, made once and kept, so re-pairing keeps the same device.
    static var deviceId: String {
        if let s = UserDefaults.standard.string(forKey: idKey), !s.isEmpty { return s }
        let s = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let id = String(s.prefix(16))
        UserDefaults.standard.set(id, forKey: idKey)
        return id
    }

    /// Turns "example.onrender.com" or "http://…" into a clean "https://host[/path]" with no trailing slash.
    static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        if !s.contains("://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

enum RelayStatus: Equatable {
    case off, connecting, online, failed(String)
}

/// The persistent WebSocket client. One shared instance; it reconnects on its own while enabled.
final class RelayAgent: NSObject, ObservableObject, URLSessionWebSocketDelegate {
    static let shared = RelayAgent()

    @Published var status: RelayStatus = .off

    private var session: URLSession!
    private var task: URLSessionWebSocketTask?
    private var wanted = false
    private var generation = 0
    private var backoff: TimeInterval = 1
    private var live = Set<UInt32>()                 // request ids still streaming
    private let liveLock = NSLock()
    private let ctl = DispatchQueue(label: "photodoor.relay.ctl")      // guards task/generation/wanted
    private let work = DispatchQueue(label: "photodoor.relay.work", attributes: .concurrent)

    private override init() {
        super.init()
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = true
        cfg.timeoutIntervalForRequest = 90   // tolerate a free host waking from sleep
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }

    var statusText: String {
        switch status {
        case .off: return "متوقف"
        case .connecting: return "يحاول الاتصال…"
        case .online: return "متصل ✓"
        case .failed(let m): return m
        }
    }

    private func setStatus(_ s: RelayStatus) {
        DispatchQueue.main.async { if self.status != s { self.status = s } }
    }

    // MARK: lifecycle (all state changes run on `ctl`)

    func start() {
        guard RemoteShare.isOn, !RemoteShare.relayURL.isEmpty, !RemoteShare.token.isEmpty else {
            stop(); return
        }
        ctl.async {
            if self.wanted { return }               // already connected or reconnecting
            self.wanted = true
            self.backoff = 1
            self.connectLocked()
        }
    }

    func stop() {
        ctl.async {
            self.wanted = false
            self.generation += 1
            self.task?.cancel(with: .goingAway, reason: nil)
            self.task = nil
            self.liveLock.lock(); self.live.removeAll(); self.liveLock.unlock()
            self.setStatus(.off)
        }
    }

    /// Reconnect from scratch after config changes (new server/token).
    func restart() {
        ctl.async {
            self.wanted = false
            self.generation += 1
            self.task?.cancel(with: .goingAway, reason: nil)
            self.task = nil
        }
        start()
    }

    private func connectLocked() {
        guard wanted else { return }
        generation += 1
        let gen = generation
        let base = RemoteShare.relayURL
        guard var comp = URLComponents(string: base) else { setStatus(.failed("رابط غير صحيح")); return }
        comp.scheme = (comp.scheme == "http") ? "ws" : "wss"
        var p = comp.path
        while p.hasSuffix("/") { p.removeLast() }
        comp.path = p + "/agent"
        comp.queryItems = [
            URLQueryItem(name: "id", value: RemoteShare.deviceId),
            URLQueryItem(name: "name", value: LaptopShare.deviceName),
            URLQueryItem(name: "token", value: RemoteShare.token),
        ]
        guard let url = comp.url else { setStatus(.failed("رابط غير صحيح")); return }

        setStatus(.connecting)
        let t = session.webSocketTask(with: url)
        task = t
        t.resume()
        t.send(.string("{\"name\":\(jsonString(LaptopShare.deviceName))}")) { _ in }
        receive(t, gen)
    }

    private func scheduleReconnect(_ gen: Int) {
        ctl.async {
            guard self.wanted, gen == self.generation else { return }   // ignore a stale socket
            self.generation += 1                                        // invalidate this attempt
            self.task = nil
            let myGen = self.generation
            let delay = self.backoff
            self.backoff = min(self.backoff * 2, 30)
            self.setStatus(.connecting)
            self.ctl.asyncAfter(deadline: .now() + delay) {
                guard self.wanted, myGen == self.generation else { return }
                self.connectLocked()
            }
        }
    }

    // MARK: URLSessionWebSocketDelegate

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didOpenWithProtocol proto: String?) {
        ctl.async {
            if webSocketTask === self.task { self.backoff = 1; self.setStatus(.online) }
        }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        ctl.async {
            if webSocketTask === self.task { self.scheduleReconnect(self.generation) }
        }
    }

    // MARK: receive loop

    private func receive(_ t: URLSessionWebSocketTask, _ gen: Int) {
        t.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure:
                self.scheduleReconnect(gen)
            case .success(let msg):
                if case .data(let d) = msg { self.handleFrame(d, gen) }
                self.ctl.async {
                    guard gen == self.generation else { return }
                    self.receive(t, gen)
                }
            }
        }
    }

    private func handleFrame(_ data: Data, _ gen: Int) {
        let b = [UInt8](data)
        guard b.count >= 5 else { return }
        let kind = b[0]
        let reqid = UInt32(b[1]) << 24 | UInt32(b[2]) << 16 | UInt32(b[3]) << 8 | UInt32(b[4])

        switch kind {
        case 0x51: // 'Q' request
            guard b.count >= 9 else { return }
            let headLen = Int(b[5]) << 24 | Int(b[6]) << 16 | Int(b[7]) << 8 | Int(b[8])
            let headStart = 9
            let headEnd = headStart + headLen
            guard headLen >= 0, headEnd <= b.count else { return }
            let head = String(decoding: b[headStart..<headEnd], as: UTF8.self)
            let body = Data(b[headEnd...])
            liveLock.lock(); live.insert(reqid); liveLock.unlock()
            let conn = RelayConn(reqid: reqid, agent: self, gen: gen)
            work.async { PhotoServer.shared.handleRelay(head, body, conn) }
        case 0x58: // 'X' cancel
            liveLock.lock(); live.remove(reqid); liveLock.unlock()
        default:
            break
        }
    }

    // MARK: frames out (called by RelayConn, possibly from many requests at once)

    func sendData(_ reqid: UInt32, _ gen: Int, _ payload: Data, done: @escaping (Bool) -> Void) {
        liveLock.lock(); let ok = live.contains(reqid); liveLock.unlock()
        guard ok, let t = task else { done(false); return }
        t.send(.data(frame(0x44, reqid, payload))) { err in done(err == nil) } // 'D'
    }

    func end(_ reqid: UInt32, _ gen: Int) {
        liveLock.lock(); let had = live.remove(reqid) != nil; liveLock.unlock()
        guard had, let t = task else { return }
        t.send(.data(frame(0x45, reqid, Data()))) { _ in } // 'E'
    }

    private func frame(_ kind: UInt8, _ reqid: UInt32, _ payload: Data) -> Data {
        var f = Data([kind,
                      UInt8((reqid >> 24) & 0xFF), UInt8((reqid >> 16) & 0xFF),
                      UInt8((reqid >> 8) & 0xFF), UInt8(reqid & 0xFF)])
        f.append(payload)
        return f
    }

    private func jsonString(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: d, as: UTF8.self).dropFirst().dropLast())
    }

    // MARK: pairing

    /// Exchanges the access code for a lasting device token, then connects.
    func pair(relay rawURL: String, code: String, name: String, completion: @escaping (Bool, String) -> Void) {
        let base = RemoteShare.normalize(rawURL)
        guard let url = URL(string: base + "/api/pair") else {
            completion(false, "رابط غير صحيح"); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 20
        let payload: [String: String] = ["code": code, "id": RemoteShare.deviceId, "name": name]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        session.dataTask(with: req) { data, resp, err in
            let fail: (String) -> Void = { m in DispatchQueue.main.async { completion(false, m) } }
            if err != nil { fail("تعذّر الوصول للخادم. تأكّد من الرابط."); return }
            guard let http = resp as? HTTPURLResponse else { fail("رد غير متوقّع من الخادم."); return }
            if http.statusCode == 401 { fail("الرمز غير صحيح."); return }
            guard http.statusCode == 200, let data = data,
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let token = j["token"] as? String, !token.isEmpty else {
                fail("تعذّر الربط. تأكّد من الرابط والرمز."); return
            }
            RemoteShare.relayURL = base
            RemoteShare.token = token
            RemoteShare.isOn = true
            if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                UserDefaults.standard.set(name, forKey: LaptopShare.nameKey)
            }
            DispatchQueue.main.async {
                self.restart()
                completion(true, "تم الربط ✓")
            }
        }.resume()
    }
}

/// One laptop request, flowing back to the relay as DATA frames and ending with an END frame.
/// It is a `Conn`, so PhotoServer streams into it exactly as it would into a TCP socket.
final class RelayConn: Conn {
    private let reqid: UInt32
    private weak var agent: RelayAgent?
    private let gen: Int

    init(reqid: UInt32, agent: RelayAgent, gen: Int) {
        self.reqid = reqid
        self.agent = agent
        self.gen = gen
    }

    func send(_ data: Data, done: @escaping (Bool) -> Void) {
        guard let agent = agent else { done(false); return }
        agent.sendData(reqid, gen, data, done: done)
    }

    func cancel() {
        agent?.end(reqid, gen)
    }
}
