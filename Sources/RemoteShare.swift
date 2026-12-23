import Foundation
import Security
import SwiftUI

// "صوري خارج البيت": reach this phone's photos from anywhere, through a tiny relay the owner
// hosts for free (see Remote/relay). The phone keeps ONE outgoing WebSocket to the relay; the
// relay forwards each laptop request over it, and this file hands the request to the very same
// PhotoServer handler the home-Wi-Fi server uses, then streams the reply back.
//
// The owner wants to ONLY install the app on each phone — no settings to type. So:
//   * The server address + access code are baked in as defaults, and also kept in the iCloud
//     Keychain, so entering a new address on ONE phone follows all his phones automatically.
//   * On launch each phone pairs itself (gets its own device token) and connects — zero taps.
//
// Frame format on the socket (both ways):  [1 byte kind][4 bytes request-id, big-endian][payload]
//   relay -> phone:  'Q' request  = [4 bytes head length][head bytes][body bytes]
//                    'X' cancel   = (no payload)
//   phone -> relay:  'D' data     = raw HTTP response bytes (header + body, possibly in pieces)
//                    'E' end      = (no payload)

enum RemoteShare {
    // Baked-in defaults, so a fresh install works with nothing typed — as long as the owner's
    // relay is deployed at this address. If Render gives a different address, he types it once on
    // any one phone and the iCloud Keychain carries it to the rest.
    static let bakedURL = "https://photodoor-relay-6a8c21.onrender.com"
    static let bakedCode = "665858"

    // Local, per-device (not synced): this phone's identity, its token, and which server it paired with.
    static let tokenKey = "relayToken"
    static let idKey = "relayDeviceId"
    static let pairedURLKey = "relayPairedURL"
    static let onKey = "relayOn"

    // iCloud-synced (Keychain), so the server address + code follow all the owner's phones.
    private static let kcService = "com.zakaria.photodoor.relay"

    static var token: String {
        get { UserDefaults.standard.string(forKey: tokenKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: tokenKey) }
    }
    static var pairedURL: String {
        get { UserDefaults.standard.string(forKey: pairedURLKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: pairedURLKey) }
    }

    /// On by default (there is always a baked server); the owner can switch it off in Settings.
    static var isOn: Bool {
        get {
            let d = UserDefaults.standard
            return d.object(forKey: onKey) == nil ? true : d.bool(forKey: onKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: onKey) }
    }

    /// The server address actually used: the synced one if set, else the baked default.
    static var effectiveURL: String {
        let s = kcRead("relayurl")
        return s.isEmpty ? bakedURL : s
    }
    static var effectiveCode: String {
        let s = kcRead("relaycode")
        return s.isEmpty ? bakedCode : s
    }

    /// For the Settings field (what the owner last set, empty if still on the baked default).
    static var syncedURL: String { kcRead("relayurl") }

    /// Save a new server address + code; they sync to the owner's other phones via iCloud Keychain.
    static func setServer(url: String, code: String) {
        kcSave("relayurl", normalize(url))
        kcSave("relaycode", code.trimmingCharacters(in: .whitespacesAndNewlines))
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

    // MARK: iCloud-synced Keychain (same pattern as the Picsart key)

    private static func kcRead(_ account: String, synced: Bool = true) -> String {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: kcService,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: synced ? kCFBooleanTrue! : kCFBooleanFalse!,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
           let d = out as? Data, let s = String(data: d, encoding: .utf8) {
            return s
        }
        // Fall back to a phone-only copy if the synced one is not here.
        if synced {
            let local = kcRead(account, synced: false)
            return local
        }
        return ""
    }

    private static func kcSave(_ account: String, _ value: String) {
        for flag in [kCFBooleanTrue!, kCFBooleanFalse!] {
            let del: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: kcService,
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: flag,
            ]
            SecItemDelete(del as CFDictionary)
        }
        if value.isEmpty { return }
        var add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: kcService,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
            kSecAttrSynchronizable as String: kCFBooleanTrue!,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            add[kSecAttrSynchronizable as String] = kCFBooleanFalse!
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

enum RelayStatus: Equatable {
    case off, connecting, online, failed(String)
}

/// The persistent WebSocket client. One shared instance; it pairs and reconnects on its own.
final class RelayAgent: NSObject, ObservableObject, URLSessionWebSocketDelegate {
    static let shared = RelayAgent()

    @Published var status: RelayStatus = .off

    private var session: URLSession!
    private var task: URLSessionWebSocketTask?
    private var wanted = false
    private var generation = 0
    private var backoff: TimeInterval = 1
    private var live = Set<UInt32>()
    private let liveLock = NSLock()
    private let ctl = DispatchQueue(label: "photodoor.relay.ctl")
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
        case .connecting: return "يحاول الاتصال بالخادم…"
        case .online: return "متصل ✓"
        case .failed(let m): return m
        }
    }

    private func setStatus(_ s: RelayStatus) {
        DispatchQueue.main.async { if self.status != s { self.status = s } }
    }

    // MARK: lifecycle (state changes run on `ctl`)

    func start() {
        guard RemoteShare.isOn, !RemoteShare.effectiveURL.isEmpty else { stop(); return }
        ctl.async {
            if self.wanted { return }
            self.wanted = true
            self.backoff = 1
            self.beginLocked()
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

    /// Re-pair/reconnect from scratch after the owner changes the server.
    func restart() {
        ctl.async {
            self.wanted = false
            self.generation += 1
            self.task?.cancel(with: .goingAway, reason: nil)
            self.task = nil
        }
        start()
    }

    /// Decide whether we can connect straight away or must pair first.
    private func beginLocked() {
        guard wanted else { return }
        let url = RemoteShare.effectiveURL
        if !RemoteShare.token.isEmpty && RemoteShare.pairedURL == url {
            connectLocked(url)
        } else {
            autoPairLocked(url, RemoteShare.effectiveCode)
        }
    }

    /// Retry the whole begin step after a backoff (used for both pairing and socket failures).
    private func retryLocked() {
        guard wanted else { return }
        self.generation += 1
        self.task?.cancel(with: .goingAway, reason: nil)
        self.task = nil
        let myGen = generation
        let delay = backoff
        backoff = min(backoff * 2, 30)
        setStatus(.connecting)
        ctl.asyncAfter(deadline: .now() + delay) {
            guard self.wanted, myGen == self.generation else { return }
            self.beginLocked()
        }
    }

    // MARK: automatic pairing (no taps)

    private func autoPairLocked(_ base: String, _ code: String) {
        setStatus(.connecting)
        guard let url = URL(string: base + "/api/pair") else { retryLocked(); return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 25
        let payload: [String: String] = ["code": code, "id": RemoteShare.deviceId, "name": LaptopShare.deviceName]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        let gen = generation
        session.dataTask(with: req) { data, resp, _ in
            self.ctl.async {
                guard self.wanted, gen == self.generation else { return }
                if let http = resp as? HTTPURLResponse, http.statusCode == 200, let data = data,
                   let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let token = j["token"] as? String, !token.isEmpty {
                    RemoteShare.token = token
                    RemoteShare.pairedURL = base
                    self.backoff = 1
                    self.connectLocked(base)
                } else {
                    // Server not up yet, or code wrong — keep trying quietly.
                    self.retryLocked()
                }
            }
        }.resume()
    }

    // MARK: socket

    private func connectLocked(_ base: String) {
        guard wanted else { return }
        generation += 1
        let gen = generation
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
            guard self.wanted, gen == self.generation else { return }
            self.retryLocked()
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
            if webSocketTask === self.task { self.retryLocked() }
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

    // MARK: manual pairing (owner typed a new server in Settings)

    /// Saves the server (synced across his phones) and reconnects. Reports whether the server answered.
    func setServerAndConnect(url rawURL: String, code: String, completion: @escaping (Bool, String) -> Void) {
        let base = RemoteShare.normalize(rawURL)
        guard let url = URL(string: base + "/api/pair") else {
            completion(false, "رابط غير صحيح"); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 20
        let theCode = code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? RemoteShare.bakedCode : code
        let payload: [String: String] = ["code": theCode, "id": RemoteShare.deviceId, "name": LaptopShare.deviceName]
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
            RemoteShare.setServer(url: base, code: theCode)   // syncs to his other phones
            RemoteShare.token = token
            RemoteShare.pairedURL = base
            RemoteShare.isOn = true
            DispatchQueue.main.async {
                self.restart()
                completion(true, "تم الربط ✓ — باقي هواتفك رح تتصل لحالها.")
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
