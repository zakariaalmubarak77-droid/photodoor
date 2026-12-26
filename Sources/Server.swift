import Foundation
import Network
import Photos
import UIKit

/// A place to write an HTTP response to. The same request handling serves both the
/// local Wi-Fi listener (a real TCP connection) and the internet relay (one request
/// over the phone's WebSocket), so everything downstream talks to `Conn`, not NWConnection.
protocol Conn: AnyObject {
    func send(_ data: Data, done: @escaping (Bool) -> Void)
    func cancel()
}

/// The local Wi-Fi path: a plain TCP connection.
final class NWConn: Conn {
    private let c: NWConnection
    init(_ c: NWConnection) { self.c = c }
    func send(_ data: Data, done: @escaping (Bool) -> Void) {
        c.send(content: data, completion: .contentProcessed { done($0 == nil) })
    }
    func cancel() { c.cancel() }
}

final class PhotoServer {
    static let shared = PhotoServer()
    let port: UInt16 = 8080
    var onRequest: (() -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "photodoor.server", attributes: .concurrent)
    private let lock = NSLock()
    private var fetchCache: [String: PHFetchResult<PHAsset>] = [:]
    private var pending: [String: [(Bool) -> Void]] = [:]

    let pin: String = Seal.wifiPin

    /// Automatic tests on the simulator: drawn stand-in photos instead of the library (no photo access there).
    var testMode = false
    private var zipJobs: [String: [String]] = [:]

    private lazy var cacheDir: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pdcache", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    // MARK: lifecycle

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
            // No Bonjour service here on purpose: advertising one is what makes iOS ask for
            // local-network access. A plain listener accepts the laptop's connection without that question.
            l.newConnectionHandler = { [weak self] conn in
                guard let self = self else { conn.cancel(); return }
                conn.start(queue: self.queue)
                self.read(conn, Data())
            }
            l.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled:
                    guard let self = self else { return }
                    self.lock.lock()
                    self.listener = nil
                    self.lock.unlock()
                default:
                    break
                }
            }
            lock.lock()
            listener = l
            lock.unlock()
            l.start(queue: queue)
        } catch {
            lock.lock()
            listener = nil
            lock.unlock()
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
                let need = PhotoServer.contentLength(head)
                let have = buf.distance(from: r.upperBound, to: buf.endIndex)
                if need > 0 && have < need && need <= 4_000_000 && !isComplete && error == nil {
                    self.read(c, buf)
                    return
                }
                let body = need > 0 ? buf.subdata(in: r.upperBound..<buf.index(r.upperBound, offsetBy: min(need, have))) : Data()
                self.handle(NWConn(c), head, body)
            } else if isComplete || error != nil || buf.count > 65536 {
                c.cancel()
            } else {
                self.read(c, buf)
            }
        }
    }

    private static func contentLength(_ head: String) -> Int {
        for line in head.components(separatedBy: "\r\n") {
            let l = line.lowercased()
            if l.hasPrefix("content-length:") {
                return Int(l.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }
        return 0
    }

    /// Entry point for a request arriving over the internet relay (see RemoteShare.swift).
    /// The relay has already parsed and authorised the laptop; we reuse the exact same handler.
    func handleRelay(_ head: String, _ body: Data, _ conn: Conn) {
        handle(conn, head, body)
    }

    private func handle(_ c: Conn, _ head: String, _ body: Data) {
        let lines = head.components(separatedBy: "\r\n")
        let first = (lines.first ?? "").components(separatedBy: " ")
        guard first.count >= 2, first[0] == "GET" || first[0] == "POST" else {
            sendText(c, status: "405 Method Not Allowed", text: "GET only")
            return
        }
        let method = first[0]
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
            let qs = String(target[target.index(after: q)...])
            for pair in qs.components(separatedBy: "&") {
                let kv = pair.components(separatedBy: "=")
                if kv.count == 2 {
                    query[kv[0]] = kv[1].removingPercentEncoding ?? kv[1]
                }
            }
        }
        onRequest?()

        if path == "/who" {
            let who: [String: Any] = ["app": "PhotoDoor", "name": LaptopShare.deviceName]
            let data = (try? JSONSerialization.data(withJSONObject: who, options: [])) ?? Data("{}".utf8)
            send(c, type: "application/json; charset=utf-8", body: data, extra: ["Access-Control-Allow-Origin: *", "Cache-Control: no-store"])
            return
        }

        // Opening /?k=<pin> logs the browser in (Zajobb and the tests open the page this way).
        if path == "/", let k = query["k"], k == pin {
            send(c, status: "302 Found", type: "text/plain; charset=utf-8", body: Data("ok".utf8),
                 extra: ["Location: /", "Set-Cookie: pd=\(pin); Path=/; Max-Age=31536000; SameSite=Lax"])
            return
        }

        // Requests coming through the relay carry this marker (the relay sets it, strips any
        // client-supplied copy, and only forwards after the laptop signed in). So they are
        // already authorised and the browser never needs the phone's PIN.
        let viaRelay = headers["x-pd-relay"] == "1"
        let cookie = headers["cookie"] ?? ""
        let authed = viaRelay || cookie.contains("pd=\(pin)")
        if !authed {
            if path == "/" {
                send(c, type: "text/html; charset=utf-8", body: Data(Web.login.utf8))
            } else {
                sendText(c, status: "403 Forbidden", text: "forbidden")
            }
            return
        }

        if method == "POST" {
            if path == "/api/zip" {
                let ids = String(decoding: body, as: UTF8.self)
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                let token = UUID().uuidString
                lock.lock(); zipJobs[token] = ids; lock.unlock()
                let data = (try? JSONSerialization.data(withJSONObject: ["job": token, "count": ids.count], options: [])) ?? Data("{}".utf8)
                send(c, type: "application/json; charset=utf-8", body: data, extra: ["Cache-Control: no-store"])
            } else if path == "/api/setkey" {
                // The owner manages the Picsart key from the laptop; it is saved to the phone's
                // iCloud-synced Keychain, so it follows all his phones. Write-only: never returned.
                let key = String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                KeyStore.save(key)
                let data = (try? JSONSerialization.data(withJSONObject: ["ok": !KeyStore.load().isEmpty], options: [])) ?? Data("{}".utf8)
                send(c, type: "application/json; charset=utf-8", body: data, extra: ["Cache-Control: no-store"])
            } else {
                sendText(c, status: "405 Method Not Allowed", text: "no")
            }
            return
        }

        switch path {
        case "/":
            // Over the relay, hide the Wi-Fi device scanner (the relay dashboard picks the phone).
            var html = Web.gallery
            if viaRelay {
                html = html.replacingOccurrences(of: "<body>", with: "<body><script>window.PD_RELAY=1</script>")
            }
            send(c, type: "text/html; charset=utf-8", body: Data(html.utf8))
        case "/zip":
            lock.lock()
            let ids = zipJobs.removeValue(forKey: query["job"] ?? "")
            lock.unlock()
            if let ids = ids {
                runZip(c, ids: ids)
            } else {
                sendText(c, status: "404 Not Found", text: "no job")
            }
        case "/key":
            send(c, type: "text/html; charset=utf-8", body: Data(Web.keyPage.utf8))
        case "/api/keystatus":
            // Only whether a key is set, plus a masked tail — never the key itself.
            let k = KeyStore.load()
            var info: [String: Any] = ["set": !k.isEmpty]
            if k.count >= 4 { info["hint"] = "••••" + String(k.suffix(4)) }
            let data = (try? JSONSerialization.data(withJSONObject: info, options: [])) ?? Data("{}".utf8)
            send(c, type: "application/json; charset=utf-8", body: data, extra: ["Cache-Control: no-store"])
        case "/api/list":
            list(c, query)
        case "/thumb":
            let s = CGFloat(min(800, max(128, Int(query["s"] ?? "") ?? 320)))
            image(c, query, size: s, fill: true, quality: 0.78)
        case "/view":
            image(c, query, size: 2400, fill: false, quality: 0.88)
        case "/full":
            full(c, query, range: headers["range"])
        default:
            sendText(c, status: "404 Not Found", text: "not found")
        }
    }

    // MARK: responses

    private func send(_ c: Conn, status: String = "200 OK", type: String, body: Data, extra: [String] = []) {
        var h = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        for e in extra { h += e + "\r\n" }
        h += "\r\n"
        var out = Data(h.utf8)
        out.append(body)
        c.send(out) { _ in c.cancel() }
    }

    private func sendText(_ c: Conn, status: String, text: String) {
        send(c, status: status, type: "text/plain; charset=utf-8", body: Data(text.utf8))
    }

    // MARK: library

    private func fetch(_ kind: String, refresh: Bool) -> PHFetchResult<PHAsset> {
        lock.lock()
        let cached = fetchCache[kind]
        lock.unlock()
        if let cached = cached, !refresh { return cached }
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result: PHFetchResult<PHAsset>
        if kind == "h" {
            o.includeHiddenAssets = true
            let albums = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumAllHidden, options: nil)
            if let hidden = albums.firstObject {
                result = PHAsset.fetchAssets(in: hidden, options: o)
            } else {
                o.predicate = NSPredicate(format: "mediaType == %d", -99)
                result = PHAsset.fetchAssets(with: o)
            }
        } else if kind == "i" {
            result = PHAsset.fetchAssets(with: .image, options: o)
        } else if kind == "v" {
            result = PHAsset.fetchAssets(with: .video, options: o)
        } else {
            result = PHAsset.fetchAssets(with: o)
        }
        lock.lock()
        fetchCache[kind] = result
        lock.unlock()
        return result
    }

    private func asset(_ query: [String: String]) -> PHAsset? {
        guard let id = query["id"], !id.isEmpty else { return nil }
        let o = PHFetchOptions()
        o.includeHiddenAssets = true
        return PHAsset.fetchAssets(withLocalIdentifiers: [id], options: o).firstObject
    }

    private func list(_ c: Conn, _ query: [String: String]) {
        if testMode {
            let kind = query["kind"] ?? "a"
            let offset = max(0, Int(query["offset"] ?? "0") ?? 0)
            let limit = min(500, max(1, Int(query["limit"] ?? "200") ?? 200))
            var all: [[String: Any]] = []
            if kind != "h" {
                let now = Date().timeIntervalSince1970
                for i in 0..<140 {
                    let video = i % 7 == 3
                    if kind == "v" && !video { continue }
                    if kind == "i" && video { continue }
                    var item: [String: Any] = ["id": "mock-\(i)", "t": video ? "v" : "i", "d": Int(now) - i * 86400 * 3]
                    if video { item["s"] = 15 + i }
                    all.append(item)
                }
            }
            let end = min(all.count, offset + limit)
            let items = offset < end ? Array(all[offset..<end]) : []
            let payload: [String: Any] = ["total": all.count, "offset": offset, "items": items]
            let data = (try? JSONSerialization.data(withJSONObject: payload, options: [])) ?? Data("{}".utf8)
            send(c, type: "application/json; charset=utf-8", body: data, extra: ["Cache-Control: no-store"])
            return
        }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            sendText(c, status: "503 Service Unavailable", text: "no photo permission")
            return
        }
        let kind = query["kind"] ?? "a"
        let offset = max(0, Int(query["offset"] ?? "0") ?? 0)
        let limit = min(500, max(1, Int(query["limit"] ?? "200") ?? 200))
        let result = fetch(kind, refresh: offset == 0)
        var items: [[String: Any]] = []
        let end = min(result.count, offset + limit)
        if offset < end {
            for i in offset..<end {
                let a = result.object(at: i)
                var item: [String: Any] = [
                    "id": a.localIdentifier,
                    "t": a.mediaType == .video ? "v" : "i",
                    "d": Int(a.creationDate?.timeIntervalSince1970 ?? 0)
                ]
                if a.mediaType == .video { item["s"] = Int(a.duration) }
                items.append(item)
            }
        }
        let payload: [String: Any] = ["total": result.count, "offset": offset, "items": items]
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [])) ?? Data("{}".utf8)
        send(c, type: "application/json; charset=utf-8", body: data, extra: ["Cache-Control: no-store"])
    }

    private func image(_ c: Conn, _ query: [String: String], size: CGFloat, fill: Bool, quality: CGFloat) {
        if testMode, let id = query["id"], id.hasPrefix("mock-") {
            let img = PhotoServer.mockImage(id, size: fill ? CGSize(width: size, height: size) : CGSize(width: size * 0.75, height: size))
            send(c, type: "image/jpeg", body: img.jpegData(compressionQuality: quality) ?? Data())
            return
        }
        guard let a = asset(query) else {
            sendText(c, status: "404 Not Found", text: "no asset")
            return
        }
        let opt = PHImageRequestOptions()
        opt.deliveryMode = .highQualityFormat
        opt.resizeMode = .fast
        opt.isNetworkAccessAllowed = true
        opt.isSynchronous = false
        var answered = false
        let answerLock = NSLock()
        PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: size, height: size), contentMode: fill ? .aspectFill : .aspectFit, options: opt) { [weak self] img, info in
            guard let self = self else { return }
            if let degraded = info?[PHImageResultIsDegradedKey] as? Bool, degraded { return }
            answerLock.lock()
            let already = answered
            answered = true
            answerLock.unlock()
            if already { return }
            self.queue.async {
                if let img = img, let data = img.jpegData(compressionQuality: quality) {
                    self.send(c, type: "image/jpeg", body: data, extra: ["Cache-Control: private, max-age=86400"])
                } else {
                    self.sendText(c, status: "404 Not Found", text: "no image")
                }
            }
        }
    }

    // MARK: original files

    private func full(_ c: Conn, _ query: [String: String], range: String?) {
        guard let id = query["id"], !id.isEmpty else {
            sendText(c, status: "404 Not Found", text: "no asset")
            return
        }
        let download = query["dl"] == "1"
        original(id: id) { [weak self] url, name, _, _ in
            guard let self = self else { c.cancel(); return }
            if let url = url {
                self.sendFile(c, url: url, name: name, range: range, download: download)
            } else {
                self.sendText(c, status: name.isEmpty ? "404 Not Found" : "500 Internal Server Error", text: "could not fetch original")
            }
        }
    }

    /// The original file of one photo or video, copied from the library (or iCloud) into the cache.
    /// `created` is true when this call made the copy, so a ZIP download can remove it again.
    private func original(id: String, completion: @escaping (URL?, String, Date?, Bool) -> Void) {
        if testMode && id.hasPrefix("mock-") {
            let n = Int(id.dropFirst(5)) ?? 0
            let name = String(format: "IMG_%04d.JPG", n)
            let url = cacheDir.appendingPathComponent(id + ".jpg")
            let data = PhotoServer.mockImage(id, size: CGSize(width: 1200, height: 1600)).jpegData(compressionQuality: 0.85) ?? Data()
            try? data.write(to: url)
            completion(url, name, Date().addingTimeInterval(Double(-n * 86400 * 3)), true)
            return
        }
        let o = PHFetchOptions()
        o.includeHiddenAssets = true
        guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: o).firstObject else {
            completion(nil, "", nil, false)
            return
        }
        let resources = PHAssetResource.assetResources(for: a)
        let wanted: PHAssetResourceType = a.mediaType == .video ? .video : .photo
        guard let res = resources.first(where: { $0.type == wanted }) ?? resources.first else {
            completion(nil, "", a.creationDate, false)
            return
        }
        let name = res.originalFilename
        let date = a.creationDate
        let key = a.localIdentifier.replacingOccurrences(of: "/", with: "_") + "_" + name
        let url = cacheDir.appendingPathComponent(key)

        if FileManager.default.fileExists(atPath: url.path) {
            completion(url, name, date, false)
            return
        }

        let waiter: (Bool) -> Void = { ok in
            completion(ok ? url : nil, name, date, true)
        }
        lock.lock()
        if pending[key] != nil {
            pending[key]?.append(waiter)
            lock.unlock()
            return
        }
        pending[key] = [waiter]
        lock.unlock()

        trimCache()
        let tmp = cacheDir.appendingPathComponent(key + ".part")
        try? FileManager.default.removeItem(at: tmp)
        let opt = PHAssetResourceRequestOptions()
        opt.isNetworkAccessAllowed = true
        PHAssetResourceManager.default().writeData(for: res, toFile: tmp, options: opt) { [weak self] error in
            guard let self = self else { return }
            var ok = false
            if error == nil {
                try? FileManager.default.removeItem(at: url)
                do {
                    try FileManager.default.moveItem(at: tmp, to: url)
                    ok = true
                } catch {
                    ok = false
                }
            }
            self.lock.lock()
            let waiters = self.pending[key] ?? []
            self.pending[key] = nil
            self.lock.unlock()
            self.queue.async {
                for w in waiters { w(ok) }
            }
        }
    }

    // MARK: ZIP of the chosen photos

    private func runZip(_ c: Conn, ids: [String]) {
        let z = ZipStream(c)
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd_HH-mm"
        z.begin(filename: "PhotoDoor-\(df.string(from: Date())).zip") { [weak self] ok in
            guard let self = self, ok else { c.cancel(); return }
            self.zipNext(c, z, ids, 0)
        }
    }

    private func zipNext(_ c: Conn, _ z: ZipStream, _ ids: [String], _ i: Int) {
        if i >= ids.count {
            let finish = { z.finish { _ in c.cancel() } }
            if z.failed.isEmpty {
                finish()
            } else {
                let text = "هذه الملفات ما قدر الهاتف يجيبها (غالباً من iCloud):\n\n" + z.failed.joined(separator: "\n") + "\n"
                let url = cacheDir.appendingPathComponent("failed-\(UUID().uuidString).txt")
                try? Data(text.utf8).write(to: url)
                z.addFile(url, name: "لم-ينزل.txt", date: Date()) { _ in
                    try? FileManager.default.removeItem(at: url)
                    finish()
                }
            }
            return
        }
        original(id: ids[i]) { [weak self] url, name, date, created in
            guard let self = self else { c.cancel(); return }
            guard let url = url else {
                z.markFailed(name.isEmpty ? ids[i] : name)
                self.queue.async { self.zipNext(c, z, ids, i + 1) }
                return
            }
            z.addFile(url, name: name, date: date ?? Date()) { ok in
                if created { try? FileManager.default.removeItem(at: url) }
                if ok {
                    self.queue.async { self.zipNext(c, z, ids, i + 1) }
                } else {
                    c.cancel()
                }
            }
        }
    }

    static func mockImage(_ id: String, size: CGSize) -> UIImage {
        let n = Int(id.dropFirst(5)) ?? 0
        let hue = CGFloat((n * 37) % 360) / 360
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            UIColor(hue: hue, saturation: 0.45, brightness: 0.75, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: hue, saturation: 0.6, brightness: 0.5, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: size.width * 0.15, y: size.height * 0.45, width: size.width * 0.7, height: size.width * 0.7))
            let p = NSMutableParagraphStyle()
            p.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: size.width * 0.22, weight: .bold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: p,
            ]
            ("\(n)" as NSString).draw(in: CGRect(x: 0, y: size.height * 0.12, width: size.width, height: size.width * 0.3), withAttributes: attrs)
        }
    }

    private func trimCache() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.contentModificationDateKey], options: []) else { return }
        let cutoff = Date().addingTimeInterval(-1800)
        for f in files {
            if f.pathExtension == "part" { continue }
            let values = try? f.resourceValues(forKeys: [.contentModificationDateKey])
            if let m = values?.contentModificationDate, m < cutoff {
                try? fm.removeItem(at: f)
            }
        }
    }

    private func mime(_ name: String, download: Bool) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "heic", "heif": return "image/heic"
        case "gif": return "image/gif"
        case "mp4", "m4v": return "video/mp4"
        case "mov": return download ? "video/quicktime" : "video/mp4"
        default: return "application/octet-stream"
        }
    }

    private func sendFile(_ c: Conn, url: URL, name: String, range: String?, download: Bool) {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard let sizeNumber = attrs?[.size] as? NSNumber, let fh = try? FileHandle(forReadingFrom: url) else {
            sendText(c, status: "500 Internal Server Error", text: "file error")
            return
        }
        let size = sizeNumber.uint64Value
        var start: UInt64 = 0
        var end: UInt64 = size > 0 ? size - 1 : 0
        var partial = false
        if let r = range, r.hasPrefix("bytes="), size > 0 {
            let spec = String(r.dropFirst(6)).components(separatedBy: ",")[0]
            let parts = spec.components(separatedBy: "-")
            if parts.count == 2 {
                if let s = UInt64(parts[0]) {
                    start = min(s, size - 1)
                    if let e = UInt64(parts[1]) { end = min(e, size - 1) }
                    partial = true
                } else if let suffix = UInt64(parts[1]), suffix > 0 {
                    start = size > suffix ? size - suffix : 0
                    partial = true
                }
            }
        }
        if end < start { end = start }
        let length: UInt64 = size == 0 ? 0 : end - start + 1
        var h = "HTTP/1.1 \(partial ? "206 Partial Content" : "200 OK")\r\n"
        h += "Content-Type: \(mime(name, download: download))\r\n"
        h += "Content-Length: \(length)\r\n"
        h += "Accept-Ranges: bytes\r\n"
        if partial { h += "Content-Range: bytes \(start)-\(end)/\(size)\r\n" }
        if download {
            let safeName = name.replacingOccurrences(of: "\"", with: "")
            h += "Content-Disposition: attachment; filename=\"\(safeName)\"\r\n"
        }
        h += "Connection: close\r\n\r\n"
        do {
            try fh.seek(toOffset: start)
        } catch {
            try? fh.close()
            c.cancel()
            return
        }
        c.send(Data(h.utf8)) { [weak self] ok in
            if !ok {
                try? fh.close()
                c.cancel()
                return
            }
            self?.pump(c, fh, length)
        }
    }

    private func pump(_ c: Conn, _ fh: FileHandle, _ remaining: UInt64) {
        if remaining == 0 {
            try? fh.close()
            c.cancel()
            return
        }
        let n = Int(min(remaining, 262144))
        let data = fh.readData(ofLength: n)
        if data.isEmpty {
            try? fh.close()
            c.cancel()
            return
        }
        c.send(data) { [weak self] ok in
            if !ok {
                try? fh.close()
                c.cancel()
                return
            }
            guard let self = self else {
                try? fh.close()
                c.cancel()
                return
            }
            self.queue.async {
                self.pump(c, fh, remaining - UInt64(data.count))
            }
        }
    }
}
