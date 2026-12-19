import SwiftUI
import Photos

struct AITool: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
    let price: String
    var needsPrompt = false
    var needsSecondImage = false
    var placeholder = ""
    var suggestions: [String] = []
    let models: [AIModel]

    static let removeBG = AITool(id: "removebg", title: "إزالة الخلفية", icon: "scissors", price: "$0.001", models: [.removeBG])
    static let enhance = AITool(id: "enhance", title: "تحسين الجودة", icon: "sparkles", price: "$0.044", models: [.enhance])
    static let upscale = AITool(id: "upscale", title: "تكبير 4K", icon: "arrow.up.left.and.arrow.down.right", price: "$0.13", models: [.upscale])
    static let edit = AITool(id: "edit", title: "تعديل بالكتابة", icon: "text.bubble.fill", price: "من $0.01", needsPrompt: true,
                             placeholder: "اكتب التعديل المطلوب",
                             suggestions: ["Make it look like a professional studio photo", "Change the shirt color to red", "Remove the people in the background", "Turn it into a cartoon drawing", "Make it night time with city lights"],
                             models: AIModel.editors)
    static let background = AITool(id: "bg", title: "خلفية بالكتابة", icon: "photo.on.rectangle.angled", price: "~$0.01", needsPrompt: true,
                                   placeholder: "صف الخلفية الجديدة",
                                   suggestions: ["Sunset beach", "Modern bright office", "Snowy mountains", "Plain white studio", "Luxury hotel lobby"],
                                   models: [.changeBG])
    static let makeup = AITool(id: "makeup", title: "مكياج", icon: "face.smiling", price: "$0.011", needsPrompt: true,
                               placeholder: "صف المكياج",
                               suggestions: ["Natural everyday makeup", "Red lipstick and soft eyeliner", "Glam evening makeup", "Smoky eyes"],
                               models: [.makeup])
    static let merge = AITool(id: "merge", title: "دمج صورتين", icon: "square.on.square", price: "من $0.01", needsPrompt: true, needsSecondImage: true,
                              placeholder: "كيف تريد الدمج؟",
                              suggestions: ["Put the person from picture 1 into the scene of picture 2", "Combine both pictures into one natural photo", "Dress the person in picture 1 with the clothes from picture 2"],
                              models: [.editPicsart, .editBanana])

    static let all: [AITool] = [.removeBG, .enhance, .edit, .background, .upscale, .makeup, .merge]
    static func find(_ id: String) -> AITool? { all.first { $0.id == id } }
}

struct LocalTool: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String

    static let all: [LocalTool] = [
        LocalTool(id: "adjust", title: "ضبط", icon: "slider.horizontal.3"),
        LocalTool(id: "filters", title: "فلاتر", icon: "camera.filters"),
        LocalTool(id: "crop", title: "قص", icon: "crop.rotate"),
        LocalTool(id: "background", title: "الخلفية", icon: "person.crop.rectangle"),
        LocalTool(id: "text", title: "نص", icon: "textformat"),
        LocalTool(id: "draw", title: "رسم", icon: "pencil.tip.crop.circle"),
        LocalTool(id: "frame", title: "إطار", icon: "square.dashed"),
        LocalTool(id: "status", title: "حالة واتساب", icon: "bubble.left.and.bubble.right.fill")
    ]
}

struct HomeScreen: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var works = Works.shared
    @State private var showPicker = false
    @State private var pendingStart = ""
    @State private var hasKey = !KeyStore.load().isEmpty
    private let aiColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
    private let toolColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 22) {
                        header
                        hero
                        if !hasKey { keyBanner }
                        aiSection
                        toolsSection
                        if !works.items.isEmpty { recentSection }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear { hasKey = !KeyStore.load().isEmpty }
        .sheet(isPresented: $showPicker) {
            PhotoPickerSheet(title: "اختر صورة") { asset in
                let start = pendingStart
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    app.edit(asset: asset, start: start)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PhotoDoor")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.gradient)
                Text("استوديو صورك")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.sub)
            }
            Spacer()
            Button {
                app.tab = 2
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "creditcard.fill").font(.system(size: 12))
                    Text(money(works.spent)).font(.system(size: 13, weight: .semibold, design: .rounded))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.card2)
                .clipShape(Capsule())
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("عدّل صورك\nبالذكاء الاصطناعي")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.white)
                .lineSpacing(2)
            Text("اختر صورة من هاتفك، أو اكتب وصفاً ودع الذكاء يرسمها.")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.85))
            HStack(spacing: 10) {
                Button {
                    pendingStart = ""
                    showPicker = true
                } label: {
                    Label("اختر صورة", systemImage: "photo.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(Color.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(PressStyle())
                Button {
                    app.showGenerate = true
                } label: {
                    Label("توليد صورة", systemImage: "wand.and.stars")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(Color.white.opacity(0.2))
                        .clipShape(Capsule())
                }
                .buttonStyle(PressStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Theme.heroGradient)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: Theme.accent.opacity(0.35), radius: 18, x: 0, y: 10)
    }

    private var keyBanner: some View {
        Button {
            app.tab = 3
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "key.fill")
                    .foregroundColor(.black)
                    .frame(width: 38, height: 38)
                    .background(Theme.gold)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("أضف كود Picsart")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text("لتفعيل أدوات الذكاء الاصطناعي")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.sub)
                }
                Spacer()
                Image(systemName: "chevron.backward").foregroundColor(Theme.sub)
            }
            .padding(14)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }

    private var aiSection: some View {
        VStack(spacing: 12) {
            SectionTitle(title: "ذكاء اصطناعي", subtitle: "السعر مكتوب على كل أداة، ويُخصم من رصيدك في Picsart")
            LazyVGrid(columns: aiColumns, spacing: 10) {
                Button {
                    app.showGenerate = true
                } label: {
                    ToolTile(icon: "wand.and.stars", title: "توليد صورة", price: "من $0.0002", highlighted: true)
                }
                .buttonStyle(PressStyle())
                ForEach(AITool.all) { tool in
                    Button {
                        pendingStart = "ai:" + tool.id
                        showPicker = true
                    } label: {
                        ToolTile(icon: tool.icon, title: tool.title, price: tool.price, highlighted: true)
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }

    private var toolsSection: some View {
        VStack(spacing: 12) {
            SectionTitle(title: "أدوات مجانية", subtitle: "تعمل على الهاتف نفسه، بدون إنترنت")
            LazyVGrid(columns: toolColumns, spacing: 6) {
                ForEach(LocalTool.all) { tool in
                    Button {
                        pendingStart = "panel:" + tool.id
                        showPicker = true
                    } label: {
                        ToolTile(icon: tool.icon, title: tool.title, compact: true)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.vertical, 8)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var recentSection: some View {
        VStack(spacing: 12) {
            HStack {
                SectionTitle(title: "آخر أعمالي")
                Button("الكل") { app.tab = 2 }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Theme.accent2)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(works.items.prefix(12)) { item in
                        WorkThumb(item: item)
                            .frame(width: 110, height: 110)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .onTapGesture {
                                if let img = Works.shared.image(item) { app.edit(image: img) }
                            }
                    }
                }
            }
        }
    }
}

// MARK: - Settings

struct SettingsScreen: View {
    @ObservedObject private var works = Works.shared
    @State private var key = KeyStore.load()
    @State private var note = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        card {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("كود Picsart", systemImage: "key.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.white)
                                SecureField("الصق الكود هنا", text: $key)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(12)
                                    .background(Theme.card2)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundColor(.white)
                                HStack(spacing: 10) {
                                    small("لصق", "doc.on.clipboard") {
                                        if let s = UIPasteboard.general.string {
                                            key = s.trimmingCharacters(in: .whitespacesAndNewlines)
                                        }
                                    }
                                    small("حفظ", "checkmark") {
                                        KeyStore.save(key)
                                        note = key.isEmpty ? "تم حذف الكود" : "تم الحفظ ✓"
                                    }
                                    small("حذف", "trash") {
                                        key = ""
                                        KeyStore.save("")
                                        note = "تم حذف الكود"
                                    }
                                }
                                if !note.isEmpty {
                                    Text(note).font(.footnote).foregroundColor(Theme.good)
                                }
                                Text("الكود يُحفظ داخل هذا الهاتف فقط. الأدوات المجانية تعمل بدون كود.")
                                    .font(.footnote)
                                    .foregroundColor(Theme.sub)
                            }
                        }
                        card {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("الرصيد", systemImage: "creditcard.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.white)
                                HStack {
                                    Text("المصروف من هذا التطبيق")
                                        .foregroundColor(Theme.sub)
                                    Spacer()
                                    Text(money(works.spent))
                                        .font(.system(size: 17, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                }
                                .font(.system(size: 14))
                                HStack(spacing: 10) {
                                    small("صفّر العدّاد", "arrow.counterclockwise") { works.resetSpend() }
                                    small("حسابي في Picsart", "safari") {
                                        if let u = URL(string: "https://picsart.com/api-platform/dashboard/billing") {
                                            UIApplication.shared.open(u)
                                        }
                                    }
                                }
                                Text("الرصيد الحقيقي المتبقي تراه في حسابك في Picsart. الدفع مسبق: ما ينخصم أكثر مما شحنته.")
                                    .font(.footnote)
                                    .foregroundColor(Theme.sub)
                            }
                        }
                        Text("PhotoDoor 5.0")
                            .font(.footnote)
                            .foregroundColor(Theme.sub)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func small(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Theme.card2)
                .clipShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - Generate from text

struct GenerateScreen: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var prompt = ""
    @State private var model: AIModel = .genKlein
    @State private var ratio = "1:1"
    @State private var busy = false
    @State private var busyText = ""
    @State private var result: UIImage?
    @State private var cost: Double = 0
    @State private var errorText = ""
    @State private var showError = false
    @State private var note = ""
    private let ratios = ["1:1", "3:4", "4:3"]
    private let ideas = ["A cozy cabin in a snowy forest at night, warm lights", "Portrait of a lion wearing a suit, studio lighting", "Futuristic city at sunset, cinematic", "Minimal logo of a door made of light"]

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        if let result = result {
                            Image(uiImage: result)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            if !note.isEmpty {
                                Text(note).font(.footnote).foregroundColor(Theme.good)
                            }
                            HStack(spacing: 10) {
                                PrimaryButton(title: "فتح في المحرّر", icon: "slider.horizontal.3") {
                                    let img = result
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.edit(image: img) }
                                }
                                PrimaryButton(title: "حفظ", icon: "square.and.arrow.down") {
                                    Task {
                                        let ok = await PhotoSaver.save(result)
                                        note = ok ? "تم الحفظ في الصور ✓" : "تعذّر الحفظ"
                                    }
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            Text("صف الصورة").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                            TextField("مثال: A red sports car on a mountain road", text: $prompt, axis: .vertical)
                                .lineLimit(3...6)
                                .padding(12)
                                .background(Theme.card2)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundColor(.white)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(ideas, id: \.self) { idea in
                                        Button { prompt = idea } label: {
                                            Text(idea)
                                                .font(.system(size: 12))
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 8)
                                                .background(Theme.card2)
                                                .clipShape(Capsule())
                                        }
                                    }
                                }
                            }
                            Text("الكتابة بالإنجليزية تعطي نتيجة أدق.")
                                .font(.footnote).foregroundColor(Theme.sub)
                        }
                        .padding(16)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                        VStack(alignment: .leading, spacing: 10) {
                            Text("النموذج").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                            ForEach(AIModel.generators) { m in
                                Button { model = m } label: {
                                    HStack {
                                        Image(systemName: model == m ? "largecircle.fill.circle" : "circle")
                                            .foregroundColor(model == m ? Theme.accent2 : Theme.sub)
                                        Text(m.title).foregroundColor(.white).font(.system(size: 15))
                                        Spacer()
                                        PriceTag(text: m.price)
                                    }
                                    .padding(.vertical, 6)
                                }
                            }
                            Text("المقاس").font(.system(size: 15, weight: .semibold)).foregroundColor(.white).padding(.top, 6)
                            HStack(spacing: 8) {
                                ForEach(ratios, id: \.self) { r in
                                    Button { ratio = r } label: { Chip(title: r, selected: ratio == r) }
                                }
                            }
                        }
                        .padding(16)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                        PrimaryButton(title: "توليد  •  " + model.price, icon: "wand.and.stars") { generate() }
                            .disabled(busy)
                    }
                    .padding(16)
                }
                if busy {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView().scaleEffect(1.4).tint(.white)
                        Text(busyText).foregroundColor(.white).font(.callout)
                    }
                }
            }
            .navigationTitle("توليد صورة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("إغلاق") { dismiss() }
                }
            }
            .alert("تنبيه", isPresented: $showError) {
                Button("حسناً", role: .cancel) {}
            } message: {
                Text(errorText)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func generate() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            errorText = "اكتب وصف الصورة أولاً."
            showError = true
            return
        }
        if KeyStore.load().isEmpty {
            errorText = "أضف كود Picsart من الإعدادات أولاً."
            showError = true
            return
        }
        busy = true
        busyText = "تجهيز…"
        note = ""
        let m = model
        let r = ratio
        Task {
            do {
                let res = try await PicsartClient.shared.run(model: m, images: [], prompt: text, extra: ["aspectRatio": r]) { t in
                    DispatchQueue.main.async { busyText = t }
                }
                busy = false
                result = res.image
                cost = res.credits ?? 0
                Works.shared.addSpend(cost)
                Works.shared.add(image: res.image, title: "توليد: " + m.title, cost: cost)
                note = "تم ✓  التكلفة: " + money(cost)
            } catch {
                busy = false
                errorText = error.localizedDescription
                showError = true
            }
        }
    }
}
