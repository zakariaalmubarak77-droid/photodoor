import Foundation
import SwiftUI

// A per-install activation gate. The app stays locked until a short code — shown on the owner's
// own laptop page and valid for only a few minutes — is entered and confirmed by the owner's
// relay server. No code, no secret, and no list of valid codes lives in the app: the relay alone
// decides, so unpacking the file reveals nothing that would let anyone activate it. It is
// per device — each fresh install asks again.
enum Activation {
    private static let key = "actToken"

    /// True once this install has been activated against the server.
    static var isActive: Bool {
        !(UserDefaults.standard.string(forKey: key) ?? "").isEmpty
    }

    static func save(_ token: String) {
        UserDefaults.standard.set(token, forKey: key)
    }

    /// Ask the owner's relay whether `code` is valid for this device. Calls back on the main thread.
    static func check(_ code: String, completion: @escaping (Bool, String) -> Void) {
        let base = RemoteShare.effectiveURL
        guard let url = URL(string: base + Seal.str("dUCUmQJhaj3pq9uMew==")) else {
            completion(false, "تعذّر الاتصال، جرّب مرّة ثانية."); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 60   // the free server may be waking from sleep on the first try
        let payload: [String: String] = ["code": code, "id": RemoteShare.deviceId]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        URLSession.shared.dataTask(with: req) { data, resp, err in
            let done: (Bool, String) -> Void = { ok, m in DispatchQueue.main.async { completion(ok, m) } }
            if err != nil { done(false, "تعذّر الاتصال، جرّب مرّة ثانية."); return }
            guard let http = resp as? HTTPURLResponse else {
                done(false, "تعذّر الاتصال، جرّب مرّة ثانية."); return
            }
            if http.statusCode == 200, let data = data,
               let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               (j["ok"] as? Bool) == true, let token = j["token"] as? String, !token.isEmpty {
                Activation.save(token)
                done(true, "")
            } else {
                done(false, "الرمز غير صحيح أو انتهت صلاحيته.")
            }
        }.resume()
    }
}

/// The lock screen shown before the app opens, until a valid code is entered.
struct ActivationView: View {
    let onDone: () -> Void

    @State private var code = ""
    @State private var busy = false
    @State private var msg = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color(red: 0.055, green: 0.055, blue: 0.07).ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                (Text("Photo") + Text("Door").foregroundColor(Theme.accent))
                    .font(.system(size: 34, weight: .bold))
                    .environment(\.layoutDirection, .leftToRight)
                Text("أدخل رمز التفعيل")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(.white)
                Text("الرمز من صفحتك على الكمبيوتر")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.55))

                TextField("", text: $code)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .focused($focused)
                    .frame(width: 220, height: 66)
                    .background(Color.white.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .environment(\.layoutDirection, .leftToRight)
                    .onChange(of: code) { v in
                        let digits = String(v.filter { $0.isNumber }.prefix(6))
                        if digits != code { code = digits }
                        msg = ""
                    }

                Button(action: submit) {
                    Group {
                        if busy {
                            ProgressView().tint(.white)
                        } else {
                            Text("تفعيل").font(.system(size: 18, weight: .bold)).foregroundColor(.white)
                        }
                    }
                    .frame(width: 220, height: 54)
                    .background(code.count == 6 ? Theme.accent : Theme.accent.opacity(0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .disabled(busy || code.count != 6)

                Text(msg)
                    .font(.system(size: 14))
                    .foregroundColor(Color(red: 1, green: 0.42, blue: 0.42))
                    .frame(minHeight: 20)
                    .multilineTextAlignment(.center)

                Spacer()
            }
            .padding(.horizontal, 32)
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { focused = true } }
    }

    private func submit() {
        guard code.count == 6, !busy else { return }
        busy = true
        msg = ""
        focused = false
        Activation.check(code) { ok, m in
            busy = false
            if ok {
                onDone()
            } else {
                msg = m
                code = ""
            }
        }
    }
}
