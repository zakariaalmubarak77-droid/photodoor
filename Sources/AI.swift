import Foundation
import UIKit
import Security

// MARK: - API key storage (Keychain, synced through the owner's iCloud)
// The key is saved once and follows all his phones through iCloud Keychain, and survives reinstalls,
// so he never has to type it again. An old phone-only key is migrated to the synced one automatically.

enum KeyStore {
    private static let service = Seal.keyService
    private static let account = "apikey"

    private static func read(synced: Bool) -> String {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: synced ? kCFBooleanTrue! : kCFBooleanFalse!,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
           let d = out as? Data, let s = String(data: d, encoding: .utf8) {
            return s
        }
        return ""
    }

    static func load() -> String {
        let synced = read(synced: true)
        if !synced.isEmpty { return synced }
        // Migrate a key saved by an older version (phone-only) to the synced store.
        let local = read(synced: false)
        if !local.isEmpty { save(local) }
        return local
    }

    static func save(_ value: String) {
        // Remove both the synced and the old phone-only copies first.
        for flag in [kCFBooleanTrue!, kCFBooleanFalse!] {
            let del: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: flag
            ]
            SecItemDelete(del as CFDictionary)
        }
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { return }
        var add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(v.utf8),
            kSecAttrSynchronizable as String: kCFBooleanTrue!,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            // The synced copy was refused: keep it on this phone so it is never lost.
            add[kSecAttrSynchronizable as String] = kCFBooleanFalse!
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

// MARK: - Errors / results

struct AIError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct AIResult {
    let image: UIImage
    let credits: Double?
}

struct AIModel: Identifiable, Hashable {
    let id: String
    let title: String
    let price: String
    var extra: [String: String] = [:]

    // Model identifiers, service host and the "Picsart" label, scrambled so the app file names no provider.
    static let mSod = Seal.str("KkiHg0xyfWTzst7VaNBBqA==")
    static let mEnhance = Seal.str("KkiHg0xyfWTls9KZcIsJ")
    static let mBanana = Seal.str("PUSJmUNpJCfhs9XVfIkC+4TQWXM=")
    static let mChangeBG = Seal.str("KkiHg0xyfWTjtduWeY1B+I0=")
    static let mGrok = Seal.str("PVOLmwBpZCjntNSdM4EB+43UWXLzgA==")
    static let mKlein = Seal.str("KkiHg0xyfWTmsc+AM9pB8YbUHS4=")
    static let mSana = Seal.str("KkiHg0xyfWTzvNSZM5sc6IPfAG2rgQ==")
    static let tPicsart = Seal.str("CkiHg0xyfQ==")

    static let removeBG = AIModel(id: Self.mSod, title: Self.tPicsart, price: "$0.001")
    static let enhance = AIModel(id: Self.mEnhance, title: Self.tPicsart, price: "$0.044")
    static let upscale = AIModel(id: Self.mBanana, title: "Nano Banana 3", price: "$0.13", extra: ["task": "upscale", "resolution": "4K"])
    // Makeup runs through Nano Banana 3. The owner's account rejects Picsart's qwen edit model,
    // so it is removed from the whole app. EditorScreen shapes the prompt into a makeup instruction.
    static let makeup = AIModel(id: Self.mBanana, title: "Nano Banana 3", price: "$0.04")
    static let changeBG = AIModel(id: Self.mChangeBG, title: Self.tPicsart, price: "؟")
    static let changeBGAlt = AIModel(id: Self.mBanana, title: "Nano Banana 3", price: "$0.04")

    static let editBanana = AIModel(id: Self.mBanana, title: "Nano Banana 3", price: "$0.04")
    static let editGrok = AIModel(id: Self.mGrok, title: "Grok Imagine 2.0", price: "$0.07")
    static let editors: [AIModel] = [.editBanana, .editGrok]

    static let genKlein = AIModel(id: Self.mKlein, title: "Flux 2 Klein", price: "$0.015")
    static let genSana = AIModel(id: Self.mSana, title: "Sana Sprint (سريع)", price: "$0.0002")
    static let genBanana = AIModel(id: Self.mBanana, title: "Nano Banana 3", price: "$0.04")
    static let genGrok = AIModel(id: Self.mGrok, title: "Grok Imagine 2.0", price: "$0.04")
    static let generators: [AIModel] = [.genKlein, .genBanana, .genGrok, .genSana]

    // The chat's conversation brain: a text LLM that remembers the whole chat and replies in words.
    // Several providers so one that is not enabled on the account falls through to the next.
    static let brainModels: [String] = [Seal.str("PUSJmUNpJHuu6Jeecokf8g=="), Seal.str("PVGQ3RlvJCTps9M="), Seal.str("PVGQ3RguOA=="), Seal.str("OU2FhUllJDrvs9SdasVZ")]
}

// MARK: - Picsart API Platform client
// Documented endpoints (picsart.com/api-platform/docs/api-reference):
//   POST https://api.picsart.com/workflows/v1/models/submit   -> task id
//   GET  https://api.picsart.com/workflows/v1/models/{id}/result
//   Authorization: Bearer <key>
// Local photos are first sent to Picsart's own file host, which returns a link.

final class Engine {
    static let shared = Engine()
    private let base = Seal.str("MlWQgF46JmbhrdPWboEP6YvDAG6+3/T2R8JYA+g0830JbrLhYk2GDcVR6Q==")
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 120
        c.timeoutIntervalForResource = 400
        return URLSession(configuration: c)
    }()

    /// images may be empty (text-to-image).
    func run(model: AIModel, images: [UIImage], prompt: String?, extra: [String: String] = [:], progress: @escaping (String) -> Void) async throws -> AIResult {
        let key = KeyStore.load()
        if key.isEmpty { throw AIError("تواصل مع المطوّر.") }

        var links: [String] = []
        for (i, image) in images.enumerated() {
            progress(images.count > 1 ? "رفع الصورة \(i + 1) من \(images.count)…" : "رفع الصورة…")
            let prepared = FX.resized(image, maxSide: 2048)
            guard let jpeg = prepared.jpegData(compressionQuality: 0.9) else {
                throw AIError("تواصل مع المطوّر.")
            }
            do {
                links.append(try await upload(jpeg, key: key))
            } catch {
                throw AIError("تواصل مع المطوّر.")
            }
        }

        var inner: [String: Any] = [:]
        if !links.isEmpty { inner["imageUrls"] = links }
        if let p = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty {
            inner["prompt"] = p
        }
        for (k, v) in model.extra { inner[k] = v }
        for (k, v) in extra { inner[k] = v }
        return try await generate(modelID: model.id, params: inner, key: key, progress: progress)
    }

    /// Upload one image and return its Picsart URL (used by the chat so the same photo can feed
    /// both the conversation brain and the image edit without uploading twice).
    func uploadURL(_ image: UIImage, progress: @escaping (String) -> Void = { _ in }) async throws -> String {
        let key = KeyStore.load()
        if key.isEmpty { throw AIError("تواصل مع المطوّر.") }
        progress("رفع الصورة…")
        let prepared = FX.resized(image, maxSide: 2048)
        guard let jpeg = prepared.jpegData(compressionQuality: 0.9) else { throw AIError("تواصل مع المطوّر.") }
        return try await upload(jpeg, key: key)
    }

    /// Edit or draw from already-uploaded image URLs (no re-upload). images empty = text-to-image.
    func image(model: AIModel, imageURLs: [String], prompt: String?, extra: [String: String] = [:], progress: @escaping (String) -> Void) async throws -> AIResult {
        let key = KeyStore.load()
        if key.isEmpty { throw AIError("تواصل مع المطوّر.") }
        var inner: [String: Any] = [:]
        if !imageURLs.isEmpty { inner["imageUrls"] = imageURLs }
        if let p = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty {
            inner["prompt"] = p
        }
        for (k, v) in model.extra { inner[k] = v }
        for (k, v) in extra { inner[k] = v }
        return try await generate(modelID: model.id, params: inner, key: key, progress: progress)
    }

    /// The conversation brain: a text model that sees the whole chat and replies in words.
    /// Tries each model id in order so one unavailable on the account falls through to the next.
    func text(models: [String], prompt: String, imageURLs: [String] = [], progress: @escaping (String) -> Void = { _ in }) async throws -> String {
        let key = KeyStore.load()
        if key.isEmpty { throw AIError("تواصل مع المطوّر.") }
        var inner: [String: Any] = ["prompt": prompt]
        if !imageURLs.isEmpty { inner["imageUrls"] = imageURLs }
        var lastError: Error = AIError("تواصل مع المطوّر.")
        for id in models {
            do { return try await generateText(modelID: id, params: inner, key: key, progress: progress) }
            catch { lastError = error }
        }
        throw lastError
    }

    private func generateText(modelID: String, params: [String: Any], key: String, progress: @escaping (String) -> Void) async throws -> String {
        let body: [String: Any] = ["params": ["model": modelID, "params": params]]
        var req = URLRequest(url: URL(string: base + "/submit")!)
        req.httpMethod = "POST"
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        var json = try await send(req)
        var taskID = Self.taskID(json)
        var tries = 0
        while true {
            if let t = Self.resultText(json) { return t }
            let status = Self.status(json)
            if status == "FAILED" || status == "ERROR" || status == "CANCELED" || status == "CANCELLED" {
                throw AIError("تواصل مع المطوّر.")
            }
            guard let id = taskID else { throw AIError("تواصل مع المطوّر.") }
            tries += 1
            if tries > 30 { throw AIError("تواصل مع المطوّر.") }
            try await Task.sleep(nanoseconds: 2_000_000_000)
            var poll = URLRequest(url: URL(string: base + "/" + id + "/result")!)
            poll.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            json = try await send(poll)
            if let t = Self.taskID(json) { taskID = t }
        }
    }

    private func upload(_ jpeg: Data, key: String) async throws -> String {
        let boundary = "pd-" + UUID().uuidString
        var req = URLRequest(url: URL(string: Seal.str("MlWQgF46Jmb1rdaXf4xC6oPSByGvxLe6X8AFHrx3+mMWJLc="))!)
        req.httpMethod = "POST"
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
        req.setValue("api", forHTTPHeaderField: "platform")
        req.setValue("sdk", forHTTPHeaderField: "X-Touchpoint")
        var body = Data()
        func add(_ text: String) { body.append(Data(text.utf8)) }
        add("--" + boundary + "\r\nContent-Disposition: form-data; name=\"type\"\r\n\r\nediting-temp\r\n")
        add("--" + boundary + "\r\nContent-Disposition: form-data; name=\"file\"; filename=\"photo.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
        body.append(jpeg)
        add("\r\n--" + boundary + "--\r\n")
        req.httpBody = body
        let j = try await send(req)
        let candidates: [Any?] = [
            (j["response"] as? [String: Any])?["url"],
            j["url"],
            (j["data"] as? [String: Any])?["url"]
        ]
        for c in candidates {
            if let u = c as? String, u.hasPrefix("http") { return u }
        }
        throw AIError("تواصل مع المطوّر.")
    }

    private func generate(modelID: String, params: [String: Any], key: String, progress: @escaping (String) -> Void) async throws -> AIResult {
        let body: [String: Any] = ["params": ["model": modelID, "params": params]]

        progress("إرسال إلى Picsart…")
        var req = URLRequest(url: URL(string: base + "/submit")!)
        req.httpMethod = "POST"
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        var json = try await send(req)

        var credits = Self.credits(json)
        var taskID = Self.taskID(json)
        var tries = 0
        while true {
            if let u = Self.resultURL(json) {
                progress("تنزيل النتيجة…")
                let img = try await download(u)
                return AIResult(image: img, credits: credits)
            }
            let status = Self.status(json)
            if status == "FAILED" || status == "ERROR" || status == "CANCELED" || status == "CANCELLED" {
                throw AIError("تواصل مع المطوّر.")
            }
            guard let id = taskID else {
                throw AIError("تواصل مع المطوّر.")
            }
            tries += 1
            if tries > 120 { throw AIError("تواصل مع المطوّر.") }
            progress("الذكاء الاصطناعي يعمل… (\(tries * 2) ث)")
            try await Task.sleep(nanoseconds: 2_000_000_000)
            var poll = URLRequest(url: URL(string: base + "/" + id + "/result")!)
            poll.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            json = try await send(poll)
            if let c = Self.credits(json) { credits = c }
            if let t = Self.taskID(json) { taskID = t }
        }
    }

    // MARK: networking

    private func send(_ req: URLRequest) async throws -> [String: Any] {
        let (data, resp): (Data, URLResponse)
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw AIError("تواصل مع المطوّر.")
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if code < 200 || code >= 300 {
            throw AIError("تواصل مع المطوّر.")
        }
        guard let o = obj else { throw AIError("تواصل مع المطوّر.") }
        return o
    }

    private func download(_ url: URL) async throws -> UIImage {
        let (data, _) = try await session.data(from: url)
        guard let img = UIImage(data: data) else { throw AIError("تواصل مع المطوّر.") }
        return FX.normalized(img)
    }

    // MARK: tolerant JSON readers

    private static func inner(_ j: [String: Any]) -> [String: Any] {
        (j["response"] as? [String: Any]) ?? (j["data"] as? [String: Any]) ?? j
    }

    private static func status(_ j: [String: Any]) -> String {
        let r = inner(j)
        return ((r["status"] as? String) ?? "").uppercased()
    }

    private static func taskID(_ j: [String: Any]) -> String? {
        let r = inner(j)
        for k in ["id", "taskId", "task_id", "inference_id"] {
            if let s = r[k] as? String, !s.isEmpty { return s }
        }
        return nil
    }

    private static func resultURL(_ j: [String: Any]) -> URL? {
        let r = inner(j)
        guard let res = r["result"] as? [String: Any] else { return nil }
        if let s = res["url"] as? String, let u = URL(string: s), s.hasPrefix("http") { return u }
        if let items = res["items"] as? [[String: Any]] {
            for it in items {
                if let s = it["url"] as? String, let u = URL(string: s), s.hasPrefix("http") { return u }
            }
        }
        return nil
    }

    private static func resultText(_ j: [String: Any]) -> String? {
        let r = inner(j)
        if let res = r["result"] as? [String: Any] {
            if let t = res["text"] as? String, !t.isEmpty { return t }
            if let t = res["output"] as? String, !t.isEmpty { return t }
        }
        if let t = r["text"] as? String, !t.isEmpty { return t }
        return nil
    }

    private static func credits(_ j: [String: Any]) -> Double? {
        let r = inner(j)
        if let u = r["usage"] as? [String: Any] {
            if let d = u["credits"] as? Double { return d }
            if let n = u["credits"] as? NSNumber { return n.doubleValue }
        }
        return nil
    }

    private static func message(_ j: [String: Any]) -> String {
        var parts: [String] = []
        func scan(_ d: [String: Any]) {
            for k in ["message", "detail", "reason", "error", "error_description", "title"] {
                if let s = d[k] as? String, !s.isEmpty, !parts.contains(s) { parts.append(s) }
                if let sub = d[k] as? [String: Any] { scan(sub) }
            }
        }
        scan(j)
        if let r = j["response"] as? [String: Any] { scan(r) }
        if parts.isEmpty, let d = try? JSONSerialization.data(withJSONObject: j),
           let s = String(data: d, encoding: .utf8) {
            return String(s.prefix(300))
        }
        return parts.joined(separator: " — ")
    }
}
