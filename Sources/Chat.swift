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
    @State private var editModel: AIModel = .editPicsart
    @State private var drawModel: AIModel = .genKlein
    @State private var busy = false
    @State private var busyText = ""
    @State private var showPicker = false
    @State private var share: ShareItem?
    @State private var toast = ""
    @FocusState private var focused: Bool

    private let ideasEdit = ["Make it look like a professional studio photo", "Change the background to a sunset beach", "Turn it into a cartoon drawing", "Remove the people in the background"]
    private let ideasDraw = ["A cozy cabin in a snowy forest at night, warm lights", "Portrait of a lion wearing a suit, studio lighting", "Futuristic city at sunset, cinematic"]

    private var activeModel: AIModel { photo == nil ? drawModel : editModel }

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
                                Label(m.title + "  " + ltr(m.price), systemImage: editModel == m ? "checkmark" : "circle")
                            }
                        }
                    }
                    Section("عند رسم صورة جديدة") {
                        ForEach(AIModel.generators) { m in
                            Button { drawModel = m } label: {
                                Label(m.title + "  " + ltr(m.price), systemImage: drawModel == m ? "checkmark" : "circle")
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
                        messages.append(ChatMessage(fromUser: true, text: "", image: img))
                    }
                }
            }
        }
        .sheet(item: $share) { s in ShareSheet(items: [s.url]) }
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
            Text("اكتب طلبك، وأنا أنفّذه")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(Theme.text)
            Text("أرفق صورة من زر + وقل لي شو أغيّر فيها.\nأو اكتب وصفاً بدون صورة، وأرسمها لك من الصفر.\nوبعد كل نتيجة، كمّل الطلب عليها.")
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
            Text("الكتابة بالإنجليزية تعطي نتيجة أدق. كل طلب يُخصم من رصيدك حسب النموذج.")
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
                    if m.cost > 0 {
                        Text("التكلفة: " + ltr(money(m.cost)))
                            .font(.system(size: 11))
                            .foregroundColor(Theme.sub)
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
                        Text(editModel.title + "  •  " + ltr(editModel.price))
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
                Text("بدون صورة: أرسم صورة جديدة  •  " + drawModel.title + "  •  " + ltr(drawModel.price))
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
                Button { send() } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(canSend ? Theme.accent : Theme.sub.opacity(0.5))
                        .clipShape(Circle())
                }
                .disabled(!canSend)
                .accessibilityLabel("إرسال")
            }
        }
        .padding(.horizontal, Theme.pad)
        .padding(.top, 8)
    }

    private var canSend: Bool {
        !busy && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: actions

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || busy { return }
        if KeyStore.load().isEmpty {
            messages.append(ChatMessage(fromUser: false, text: "أضف كود Picsart أولاً من الإعدادات، ثم ارجع هنا.", isError: true))
            return
        }
        Haptic.tap()
        input = ""
        focused = false
        toast = ""
        messages.append(ChatMessage(fromUser: true, text: text))
        let source = photo
        let model = activeModel
        busy = true
        busyText = "تجهيز…"
        Task {
            do {
                let images: [UIImage] = source.map { [$0] } ?? []
                let extra: [String: String] = source == nil ? ["aspectRatio": "1:1"] : [:]
                let res = try await PicsartClient.shared.run(model: model, images: images, prompt: text, extra: extra) { t in
                    DispatchQueue.main.async { busyText = t }
                }
                let cost = res.credits ?? 0
                busy = false
                photo = res.image
                messages.append(ChatMessage(fromUser: false, text: "", image: res.image, cost: cost))
                Works.shared.addSpend(cost)
                Works.shared.add(image: res.image, title: (source == nil ? "رسم: " : "محادثة: ") + model.title, cost: cost)
                Haptic.done()
            } catch {
                busy = false
                messages.append(ChatMessage(fromUser: false, text: error.localizedDescription, isError: true))
            }
        }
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
