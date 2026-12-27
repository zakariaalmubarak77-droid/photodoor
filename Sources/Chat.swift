import SwiftUI
import Photos
import UIKit

// A conversation with the AI: type what you want, it draws or edits, and you keep refining the result.

struct ChatMessage: Identifiable {
    let id = UUID()
    let fromUser: Bool
    var text: String = ""
    var image: UIImage?
    var cost: Double = 0
    var isError = false
}

struct ChatScreen: View {
    @EnvironmentObject private var app: AppState
    @State private var messages: [ChatMessage] = Shot.name.hasPrefix("chat") ? ChatScreen.demo : []
    @State private var input = ""
    @State private var photo: UIImage? = Shot.name.hasPrefix("chat") ? Art.sample(2) : nil
    @State private var currentURL: String?
    @State private var brainDisabled = false
    @State private var editModel: AIModel = .editBanana
    @State private var drawModel: AIModel = .genGrok
    @State private var busy = false
    @State private var busyText = ""
    @State private var showPicker = false
    @State private var share: ShareItem?
    @State private var toast = ""
    @StateObject private var speech = Speech()
    @FocusState private var focused: Bool

    private let ideasEdit = ["Make it look like a professional studio photo", "Change the background to a sunset beach", "Turn it into a cartoon drawing", "Remove the people in the background"]
    private let ideasDraw = ["A cozy cabin in a snowy forest at night, warm lights", "Portrait of a lion wearing a suit, studio lighting", "Futuristic city at sunset, cinematic"]

    /// Stand-in conversation for automated screenshots only.
    static var demo: [ChatMessage] {
        [
            ChatMessage(fromUser: true, text: "", image: Art.sample(0)),
            ChatMessage(fromUser: true, text: "Change the background to a sunset beach"),
            ChatMessage(fromUser: false, text: "", image: Art.sample(2), cost: 0.01)
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "محادثة الذكاء") {
                Menu {
                    Section("عند تعديل صورة") {
                        ForEach(AIModel.editors) { m in
                            Button { editModel = m } label: {
                                Label(m.title, systemImage: editModel == m ? "checkmark" : "circle")
                            }
                        }
                    }
                    Section("عند رسم صورة جديدة") {
                        ForEach(AIModel.generators) { m in
                            Button { drawModel = m } label: {
                                Label(m.title, systemImage: drawModel == m ? "checkmark" : "circle")
                            }
                        }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(Theme.text)
                }
                if !messages.isEmpty {
                    Button {
                        messages = []
                        photo = nil
                        currentURL = nil
                        brainDisabled = false
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundColor(Theme.text)
                    }
                    .accessibilityLabel("محادثة جديدة")
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        if messages.isEmpty { welcome }
                        ForEach(messages) { m in
                            bubble(m).id(m.id)
                        }
                        if busy { typing.id("busy") }
                        Color.clear.frame(height: 8).id("end")
                    }
                    .padding(.horizontal, Theme.pad)
                    .padding(.top, 6)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count) { _ in
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("end", anchor: .bottom) }
                }
                .onChange(of: busy) { _ in
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
            composer
                .padding(.bottom, focused ? 8 : Theme.barSpace - 22)
        }
        .background(Theme.bg)
        .sheet(isPresented: $showPicker) {
            PhotoPickerSheet(title: "اختر صورة للمحادثة") { asset in
                Task {
                    let img = await PhotoLib.loadFull(asset, maxSide: 2048)
                    if let img = img {
                        photo = img
                        currentURL = nil
                        messages.append(ChatMessage(fromUser: true, text: "", image: img))
                    }
                }
            }
        }
        .sheet(item: $share) { s in ShareSheet(items: [s.url]) }
        .onChange(of: speech.recording) { rec in
            if !rec && toast.hasPrefix("أسمعك") { toast = "" }
        }
    }

    // MARK: pieces

    private var welcome: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles")
                .font(.system(size: 34, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 76, height: 76)
                .background(Theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.top, 18)
            Text("احكي معي، وأنا أنفّذ")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(Theme.text)
            Text("قل لي شو بدك خطوة خطوة، وأنا أتذكّر كلامنا.\nأرفق صورة وقل «غيّر كذا»، وبعدها «وكمان كذا».\nأو اكتب وصفاً بدون صورة لأرسمها لك من الصفر.")
                .font(.system(size: 14))
                .foregroundColor(Theme.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
            VStack(spacing: 8) {
                ForEach(ideasDraw, id: \.self) { idea in
                    Button { input = idea } label: { ideaRow(idea, "paintbrush.pointed") }
                        .buttonStyle(PressStyle())
                }
            }
            Text("الكتابة بالإنجليزية تعطي نتيجة أدق.")
                .font(.system(size: 12))
                .foregroundColor(Theme.sub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private func ideaRow(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundColor(Theme.accent)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.tile)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func bubble(_ m: ChatMessage) -> some View {
        HStack(alignment: .bottom) {
            if !m.fromUser { Spacer(minLength: 36) }
            VStack(alignment: .leading, spacing: 8) {
                if let img = m.image {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: m.fromUser ? 170 : .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                if !m.text.isEmpty {
                    Text(m.text)
                        .font(.system(size: 15))
                        .foregroundColor(m.fromUser ? .white : (m.isError ? Color.red : Theme.text))
                        .multilineTextAlignment(.leading)
                }
                if !m.fromUser, let img = m.image {
                    HStack(spacing: 8) {
                        SmallButton(title: "حفظ", icon: "square.and.arrow.down") { save(img) }
                        SmallButton(title: "المحرّر", icon: "slider.horizontal.3") { app.edit(image: img) }
                        SmallButton(title: "مشاركة", icon: "square.and.arrow.up") { shareImage(img) }
                    }
                }
            }
            .padding(m.image != nil && m.text.isEmpty && m.fromUser ? 6 : 12)
            .background(m.fromUser ? Theme.accent : Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            if m.fromUser { Spacer(minLength: 36) }
        }
    }

    private var typing: some View {
        HStack {
            Spacer(minLength: 36)
            HStack(spacing: 10) {
                ProgressView().tint(Theme.accent)
                Text(busyText)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.sub)
            }
            .padding(14)
            .background(Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if !toast.isEmpty {
                Text(toast)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Theme.accent)
            }
            if let photo = photo {
                HStack(spacing: 10) {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("أعدّل على هذه الصورة")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Theme.text)
                        Text(editModel.title)
                            .font(.system(size: 11))
                            .foregroundColor(Theme.sub)
                    }
                    Spacer()
                    Button { self.photo = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundColor(Theme.sub)
                    }
                    .accessibilityLabel("إزالة الصورة")
                }
                .padding(8)
                .background(Theme.tile)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                if messages.count <= 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ideasEdit, id: \.self) { idea in
                                Button { input = idea } label: {
                                    Text(idea)
                                        .font(.system(size: 12))
                                        .foregroundColor(Theme.text)
                                        .lineLimit(1)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Theme.tile)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }
                }
            } else {
                Text("بدون صورة: أرسم صورة جديدة  •  " + drawModel.title)
                    .font(.system(size: 11))
                    .foregroundColor(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .bottom, spacing: 8) {
                Button { showPicker = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(Theme.text)
                        .frame(width: 44, height: 44)
                        .background(Theme.tile)
                        .clipShape(Circle())
                }
                .accessibilityLabel("إرفاق صورة")
                TextField(photo == nil ? "صف الصورة التي تريدها…" : "شو أغيّر في الصورة؟", text: $input, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Theme.tile)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .foregroundColor(Theme.text)
                if speech.recording {
                    Button { speech.stop() } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.red)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("إيقاف التسجيل")
                } else if canSend {
                    Button { send() } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(Theme.accent)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("إرسال")
                } else {
                    Button { toggleMic() } label: {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(busy ? Theme.sub.opacity(0.5) : Theme.accent)
                            .clipShape(Circle())
                    }
                    .disabled(busy)
                    .accessibilityLabel("إدخال صوتي")
                }
            }
        }
        .padding(.horizontal, Theme.pad)
        .padding(.top, 8)
    }

    private var canSend: Bool {
        !busy && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: actions

    private struct Decision {
        let reply: String
        let action: String   // "edit" | "draw" | "none"
        let imagePrompt: String
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || busy { return }
        if KeyStore.load().isEmpty {
            messages.append(ChatMessage(fromUser: false, text: "تواصل مع المطوّر.", isError: true))
            return
        }
        Haptic.tap()
        input = ""
        focused = false
        toast = ""
        messages.append(ChatMessage(fromUser: true, text: text))
        busy = true
        busyText = "أفكّر…"
        Task {
            await handle(text)
            busy = false
        }
    }

    /// Start or stop voice input. While recording, the live transcript fills the chat box; the
    /// user reviews it and taps send (so a half-heard phrase is never sent on its own).
    private func toggleMic() {
        if speech.recording { speech.stop(); return }
        focused = false
        toast = "أسمعك… احكِ الآن"
        speech.start(text: { t in input = t }, error: { m in toast = m })
    }

    /// One conversation turn: ask the brain (which remembers the whole chat), show its words,
    /// then run any image action it asked for. If the brain is unavailable, fall back to a direct edit/draw.
    private func handle(_ text: String) async {
        var decision: Decision?
        if !brainDisabled {
            await ensureURL()
            do {
                let raw = try await Engine.shared.text(
                    models: AIModel.brainModels,
                    prompt: brainPrompt(),
                    imageURLs: currentURL.map { [$0] } ?? []
                ) { t in DispatchQueue.main.async { busyText = t } }
                decision = parseDecision(raw)
            } catch {
                brainDisabled = true   // no text model on this account: don't keep retrying this session
            }
        }

        if let d = decision {
            if !d.reply.isEmpty {
                messages.append(ChatMessage(fromUser: false, text: d.reply))
            }
            switch d.action {
            case "edit":
                await runImage(edit: true, prompt: d.imagePrompt.isEmpty ? text : d.imagePrompt)
            case "draw":
                await runImage(edit: false, prompt: d.imagePrompt.isEmpty ? text : d.imagePrompt)
            default:
                break   // pure conversation — reply only, no image, no cost
            }
        } else {
            // Brain unavailable: behave like before — edit the photo, or draw if none.
            await runImage(edit: photo != nil, prompt: text)
        }
    }

    private func runImage(edit: Bool, prompt: String) async {
        busyText = "تجهيز…"
        do {
            let result: AIResult
            if edit {
                await ensureURL()
                if let url = currentURL {
                    result = try await Engine.shared.image(model: editModel, imageURLs: [url], prompt: prompt) { t in
                        DispatchQueue.main.async { busyText = t }
                    }
                } else {
                    // Asked to edit but no photo: draw instead.
                    result = try await Engine.shared.image(model: drawModel, imageURLs: [], prompt: prompt, extra: ["aspectRatio": "1:1"]) { t in
                        DispatchQueue.main.async { busyText = t }
                    }
                }
            } else {
                result = try await Engine.shared.image(model: drawModel, imageURLs: [], prompt: prompt, extra: ["aspectRatio": "1:1"]) { t in
                    DispatchQueue.main.async { busyText = t }
                }
            }
            let cost = result.credits ?? 0
            photo = result.image
            currentURL = nil   // the new image will be re-uploaded when next needed
            messages.append(ChatMessage(fromUser: false, text: "", image: result.image, cost: cost))
            Works.shared.addSpend(cost)
            Works.shared.add(image: result.image, title: edit ? "محادثة" : "رسم", cost: cost)
            Haptic.done()
        } catch {
            messages.append(ChatMessage(fromUser: false, text: error.localizedDescription, isError: true))
        }
    }

    /// Make sure the current photo has an uploaded URL (shared by the brain and the edit).
    private func ensureURL() async {
        if currentURL != nil { return }
        guard let p = photo else { return }
        busyText = "تحضير الصورة…"
        currentURL = try? await Engine.shared.uploadURL(p)
    }

    /// Build the brain's input: a system brief + the conversation so far (already includes the new message).
    private func brainPrompt() -> String {
        var lines: [String] = []
        for m in messages.suffix(28) {
            if m.fromUser {
                if !m.text.isEmpty { lines.append("User: " + m.text) }
                else if m.image != nil { lines.append("User: [attached a photo]") }
            } else if !m.isError {
                if !m.text.isEmpty { lines.append("Assistant: " + m.text) }
                if m.image != nil { lines.append("Assistant: [produced an image]") }
            }
        }
        let hasImg = photo != nil
        let sys = """
        You are a friendly photo assistant inside a mobile app. The user may write Arabic or English; always reply briefly in the user's own language. Remember the whole conversation and let each instruction build on the previous ones.
        There is currently \(hasImg ? "a photo loaded that you can edit" : "no photo loaded").
        Decide what to do next:
        - action "edit": the user wants to change the current photo.
        - action "draw": the user wants a brand-new picture made from scratch.
        - action "none": the user is only chatting or asking, so just answer in words.
        For "edit" or "draw", write image_prompt as ONE complete, self-contained instruction in ENGLISH describing the FULL desired result, folding in everything relevant from earlier turns. For "none", image_prompt must be "".
        Reply with ONLY a JSON object and nothing else:
        {"reply": "<your short reply in the user's language>", "action": "edit|draw|none", "image_prompt": "<english instruction or empty>"}
        """
        return sys + "\n\nConversation:\n" + lines.joined(separator: "\n") + "\n\nJSON:"
    }

    private func parseDecision(_ raw: String) -> Decision? {
        guard let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}"), start < end else { return nil }
        let slice = String(raw[start...end])
        guard let data = slice.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let reply = (obj["reply"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let action = ((obj["action"] as? String) ?? "none").lowercased()
        let imagePrompt = (obj["image_prompt"] as? String) ?? (obj["imagePrompt"] as? String) ?? ""
        if reply.isEmpty && imagePrompt.isEmpty { return nil }
        return Decision(reply: reply, action: action, imagePrompt: imagePrompt)
    }

    private func save(_ image: UIImage) {
        Task {
            let ok = await PhotoSaver.save(image)
            toast = ok ? "تم الحفظ في الصور ✓" : "تعذّر الحفظ"
            if ok { Haptic.done() }
        }
    }

    private func shareImage(_ image: UIImage) {
        Task {
            let url: URL? = await Task.detached(priority: .userInitiated) {
                guard let e = FX.encoded(image) else { return nil }
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("PhotoDoor-\(Int(Date().timeIntervalSince1970)).\(e.ext)")
                do { try e.data.write(to: u) } catch { return nil }
                return u
            }.value
            if let u = url { share = ShareItem(url: u) }
        }
    }
}
