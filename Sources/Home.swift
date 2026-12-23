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
        LocalTool(id: "effects", title: "تأثيرات", icon: "wand.and.rays"),
        LocalTool(id: "crop", title: "قص", icon: "crop.rotate"),
        LocalTool(id: "background", title: "الخلفية", icon: "person.crop.rectangle"),
        LocalTool(id: "text", title: "نص", icon: "textformat"),
        LocalTool(id: "draw", title: "رسم", icon: "pencil.tip.crop.circle"),
        LocalTool(id: "frame", title: "إطار", icon: "square.dashed"),
        LocalTool(id: "status", title: "حالة واتساب", icon: "bubble.left.and.bubble.right.fill")
    ]
}

/// Frame and fit tools, shared by the editor and the home catalogue.
struct FrameOp: Identifiable {
    let id: String
    let title: String
    let icon: String
    let busy: String
    let run: (UIImage) -> UIImage

    static let all: [FrameOp] = [
        FrameOp(id: "status", title: "حالة واتساب 9:16", icon: "bubble.left.and.bubble.right.fill", busy: "تجهيز…") { FX.fitted($0, ratio: 9.0 / 16.0) },
        FrameOp(id: "square", title: "مربع 1:1", icon: "square", busy: "تجهيز…") { FX.fitted($0, ratio: 1) },
        FrameOp(id: "45", title: "4:5", icon: "rectangle.portrait", busy: "تجهيز…") { FX.fitted($0, ratio: 4.0 / 5.0) },
        FrameOp(id: "white", title: "إطار أبيض", icon: "square.dashed", busy: "إطار…") { FX.bordered($0, color: .white, fraction: 0.03) },
        FrameOp(id: "wide", title: "أبيض عريض", icon: "square.dashed", busy: "إطار…") { FX.bordered($0, color: .white, fraction: 0.07) },
        FrameOp(id: "black", title: "إطار أسود", icon: "square.dashed.inset.filled", busy: "إطار…") { FX.bordered($0, color: .black, fraction: 0.03) }
    ]
    static func find(_ id: String) -> FrameOp? { all.first { $0.id == id } }
}

/// One thing the owner can start from the home screen.
struct Launch: Identifiable {
    let id: String
    let title: String
    let icon: String
    let price: String
    /// Editor start code, or "generate".
    let start: String
    var split = false
    var fit = false
    /// Small number shown on the picture ("17 inside").
    var badge = ""
    let art: () -> UIImage
}

struct CollageInput: Identifiable {
    let id = UUID()
    let images: [UIImage]
}

struct CatalogSection: Identifiable {
    let id: String
    let title: String
    let items: [Launch]
}

enum Catalog {
    static let free = "مجاني"

    static let ai: [Launch] = {
        var out = [Launch(id: "generate", title: "توليد صورة", icon: "wand.and.stars", price: "من $0.0002", start: "generate", split: true, art: { Art.tool("generate") })]
        for t in AITool.all {
            out.append(Launch(id: "ai-" + t.id, title: t.title, icon: t.icon, price: t.price, start: "ai:" + t.id, split: true, art: { Art.tool(t.id) }))
        }
        return out
    }()

    static let quick: [Launch] = [
        Launch(id: "camera", title: "كاميرا", icon: "camera", price: free, start: "camera", art: { Art.baseSquare }),
        Launch(id: "collage", title: "كولاج", icon: "rectangle.3.group", price: free, start: "collage", art: { Art.collage })
    ] + LocalTool.all.map { t in
        Launch(id: "tool-" + t.id, title: t.title, icon: t.icon, price: free, start: "panel:" + t.id, art: { Art.baseSquare })
    }

    /// Ready backgrounds of one kind. canvas: true = an empty page to draw on, false = behind the photo's subject.
    static func backdrops(_ group: Int, canvas: Bool) -> CatalogSection {
        let titles = canvas ? ["ارسم على لون", "ارسم على تدرّج", "ارسم على نقش"] : ["خلفيات ملوّنة", "خلفيات متدرّجة", "خلفيات بنقوش"]
        return CatalogSection(id: (canvas ? "draw-" : "bg-") + String(group), title: titles[group], items: Backdrop.list(group).map { b in
            Launch(id: (canvas ? "draw-" : "bg-") + b.id, title: b.title, icon: canvas ? "pencil.tip" : "paintpalette", price: free, start: (canvas ? "canvas:" : "backdrop:") + b.id, art: { canvas ? Art.swatch(b) : Art.onBackdrop(b) })
        })
    }

    private static func groups(canvas: Bool) -> [Launch] {
        (0..<3).map { g in
            Launch(id: (canvas ? "grp-draw-" : "grp-bg-") + String(g), title: Backdrop.groupTitles[g], icon: "square.grid.2x2", price: "", start: "catalog:" + (canvas ? "draw-" : "bg-") + String(g), badge: String(Backdrop.list(g).count), art: { Art.mosaic(g) })
        }
    }

    static let backgrounds = CatalogSection(id: "backgrounds", title: "خلفيات جاهزة", items: [
        Launch(id: "bg-clear", title: "شفافة", icon: "scissors", price: free, start: "bgop:cut", art: { Art.cutout })
    ] + groups(canvas: false))

    static let drawOn = CatalogSection(id: "drawon", title: "ارسم على خلفية", items: groups(canvas: true))

    static let sizes: [Launch] = [
        Launch(id: "size-square", title: "مربع 1:1", icon: "square", price: free, start: "canvas:s0:1080x1080", art: { Art.baseSquare }),
        Launch(id: "size-story", title: "قصة 9:16", icon: "rectangle.portrait", price: free, start: "canvas:s0:1080x1920", art: { Art.baseSquare }),
        Launch(id: "size-post", title: "منشور 4:5", icon: "rectangle.portrait", price: free, start: "canvas:s0:1080x1350", art: { Art.baseSquare }),
        Launch(id: "size-cover", title: "غلاف 16:9", icon: "rectangle", price: free, start: "canvas:s0:1920x1080", art: { Art.baseSquare }),
        Launch(id: "size-a4", title: "ورقة A4", icon: "doc", price: free, start: "canvas:s0:1240x1754", art: { Art.baseSquare })
    ]

    static let drawStart: [Launch] = [
        Launch(id: "draw-new", title: "رسم جديد", icon: "plus", price: free, start: "canvas:s0", art: { Art.baseSquare }),
        Launch(id: "draw-photo", title: "على صورة", icon: "photo", price: free, start: "panel:draw", art: { Art.baseSquare }),
        Launch(id: "draw-text", title: "بطاقة نص", icon: "textformat", price: free, start: "canvas:g3", art: { Art.baseSquare })
    ]

    static let cutouts = CatalogSection(id: "cutouts", title: "إزالة الخلفية", items: [
        Launch(id: "cut-local", title: "إزالة على الهاتف", icon: "scissors", price: free, start: "bgop:cut", art: { Art.cutout }),
        Launch(id: "cut-ai", title: "إزالة بالذكاء", icon: "scissors", price: AITool.removeBG.price, start: "ai:removebg", split: true, art: { Art.tool("removebg") }),
        Launch(id: "cut-blur", title: "تمويه الخلفية", icon: "camera.aperture", price: free, start: "bgop:blur", art: { Art.blurredBack }),
        Launch(id: "cut-prompt", title: "خلفية بالكتابة", icon: "photo.on.rectangle.angled", price: AITool.background.price, start: "ai:bg", split: true, art: { Art.tool("bg") })
    ])

    static let frames = CatalogSection(id: "frames", title: "إطارات", items: FrameOp.all.map { f in
        Launch(id: "frame-" + f.id, title: f.title, icon: f.icon, price: free, start: "frame:" + f.id, fit: true, art: { Art.cached("frame-" + f.id) { f.run(Art.base) } })
    })

    static let filters = CatalogSection(id: "filters", title: "فلاتر", items: FX.presets.map { p in
        Launch(id: "filter-" + p.id, title: p.title, icon: "camera.filters", price: free, start: "filter:" + p.id, art: { Art.filter(p.id) })
    })

    static let effects = CatalogSection(id: "effects", title: "تأثيرات", items: FX.effects.map { p in
        Launch(id: "effect-" + p.id, title: p.title, icon: "wand.and.rays", price: free, start: "effect:" + p.id, art: { Art.filter(p.id) })
    })

    static let sections: [CatalogSection] = [backgrounds, cutouts, effects, frames, filters]
    private static let hidden: [CatalogSection] = (0..<3).map { backdrops($0, canvas: false) } + (0..<3).map { backdrops($0, canvas: true) } + [drawOn]
    static func find(_ id: String) -> CatalogSection? { (sections + hidden).first { $0.id == id } }
    static let everything: [Launch] = ai + quick + sizes + cutouts.items + effects.items + frames.items + filters.items
        + backdrops(0, canvas: false).items + backdrops(1, canvas: false).items + backdrops(2, canvas: false).items
}

// MARK: - Home

struct HomeScreen: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var works = Works.shared
    @ObservedObject private var lib = PhotoLib.shared
    @State private var hasKey = !KeyStore.load().isEmpty
    private let aiColumns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "PhotoDoor") {
                HeaderIcon(icon: "magnifyingglass", label: "بحث") { app.showSearch = true }
            }
            TextTabs(titles: ["صور", "ذكاء اصطناعي", "رسم", "أعمالي"], selection: $app.homeTab)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    page
                        .padding(.top, 22)
                        .padding(.bottom, Theme.barSpace + 70)
                }
                .onAppear {
                    if Shot.base == "home-2" || Shot.base == "home-3" {
                        let target = Shot.base == "home-2" ? "ai" : "frames"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { proxy.scrollTo(target, anchor: .top) }
                    }
                }
            }
            .id(app.homeTab)
            .transition(.opacity)
        }
        .background(Theme.bg)
        .onAppear { hasKey = !KeyStore.load().isEmpty }
        .onChange(of: app.tab) { _ in hasKey = !KeyStore.load().isEmpty }
    }

    @ViewBuilder
    private var page: some View {
        switch app.homeTab {
        case 1: aiTab
        case 2: drawTab
        case 3: WorksContent()
        default: photosTab
        }
    }

    // MARK: photos tab

    private var photosTab: some View {
        VStack(spacing: 30) {
            if !hasKey { keyBanner.padding(.horizontal, Theme.pad) }
            if !works.items.isEmpty { recentWorks }
            if showPhones { recentPhotos }
            quickTools
            aiRow.id("ai")
            ForEach(Catalog.sections) { section in
                sectionRow(section).id(section.id)
            }
        }
    }

    private var showPhones: Bool {
        Shot.active || (lib.access == .granted && lib.total > 0)
    }

    private var recentWorks: some View {
        VStack(spacing: 14) {
            SectionHeader(title: "آخر أعمالي", more: "المزيد") { app.home(3) }
            HRow {
                ForEach(works.items.prefix(12)) { item in
                    Button {
                        if let img = Works.shared.image(item) { app.edit(image: img) }
                    } label: {
                        WorkThumb(item: item)
                            .frame(width: 108, height: 108)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }

    private var recentPhotos: some View {
        VStack(spacing: 14) {
            SectionHeader(title: "آخر صور هاتفي", more: "المزيد") { app.go(1) }
            HRow {
                if Shot.active {
                    ForEach(0..<8, id: \.self) { i in
                        Button { app.edit(image: Art.sample(i)) } label: { phoneTile(SquareImage(image: Art.sample(i))) }
                            .buttonStyle(PressStyle())
                    }
                } else if let all = lib.all {
                    ForEach(0..<min(12, all.count), id: \.self) { i in
                        let asset = all.object(at: i)
                        Button { app.edit(asset: asset) } label: { phoneTile(Thumb(asset: asset)) }
                            .buttonStyle(PressStyle())
                    }
                }
            }
            .id(lib.version)
        }
    }

    private func phoneTile<V: View>(_ view: V) -> some View {
        view
            .frame(width: 108, height: 108)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var quickTools: some View {
        VStack(spacing: 14) {
            SectionHeader(title: "أدوات سريعة")
            HRow(spacing: 10) {
                ForEach(Catalog.quick) { item in
                    Button { app.launch(item) } label: { QuickTile(icon: item.icon, title: item.title) }
                        .buttonStyle(PressStyle())
                }
            }
        }
    }

    private var aiRow: some View {
        VStack(spacing: 14) {
            SectionHeader(title: "أدوات الذكاء الاصطناعي", more: "عرض الكل") { app.home(1) }
            HRow(spacing: 14) {
                ForEach(Catalog.ai) { item in
                    Button { app.launch(item) } label: {
                        PreviewCard(image: item.art(), title: item.title, price: item.price, width: 236, ratio: 1.47, split: item.split)
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }

    private func sectionRow(_ section: CatalogSection) -> some View {
        VStack(spacing: 14) {
            SectionHeader(title: section.title, more: "عرض الكل") { app.catalog = section }
            HRow {
                ForEach(section.items) { item in
                    Button { app.launch(item) } label: {
                        PreviewCard(image: item.art(), title: item.title, price: item.price, width: 150, fit: item.fit, split: item.split, badge: item.badge)
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }

    // MARK: draw tab

    private var drawTab: some View {
        VStack(spacing: 30) {
            tileRow("مقاسات جاهزة", Catalog.sizes)
            tileRow("الرسم", Catalog.drawStart)
            VStack(spacing: 14) {
                SectionHeader(title: Catalog.drawOn.title)
                HRow {
                    ForEach(Catalog.drawOn.items) { item in
                        Button { app.launch(item) } label: {
                            PreviewCard(image: item.art(), title: item.title, width: 150, badge: item.badge)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
            Text("تفتح صفحة فارغة في المحرّر: ارسم، أضف نصاً، ثم احفظ.")
                .font(.system(size: 14))
                .foregroundColor(Theme.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.pad)
        }
    }

    private func tileRow(_ title: String, _ items: [Launch]) -> some View {
        VStack(spacing: 14) {
            SectionHeader(title: title)
            HRow(spacing: 10) {
                ForEach(items) { item in
                    Button { app.launch(item) } label: { QuickTile(icon: item.icon, title: item.title) }
                        .buttonStyle(PressStyle())
                }
            }
        }
    }

    private var keyBanner: some View {
        Button {
            app.go(3)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "key.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.accent)
                    .frame(width: 42, height: 42)
                    .background(Theme.bg)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("أضف كود Picsart")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Theme.text)
                    Text("لتفعيل أدوات الذكاء الاصطناعي")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.sub)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.backward")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.sub)
            }
            .card(14)
        }
        .buttonStyle(PressStyle())
    }

    // MARK: AI tab

    private var aiTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !hasKey { keyBanner }
            LazyVGrid(columns: aiColumns, spacing: 20) {
                ForEach(Catalog.ai) { item in
                    Button { app.launch(item) } label: {
                        PreviewCard(image: item.art(), title: item.title, price: item.price, ratio: 1.3, split: item.split)
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
        .padding(.horizontal, Theme.pad)
    }
}

// MARK: - Sheets: new, search, see-all

struct NewSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            SheetHeader(title: "جديد") { dismiss() }
            VStack(spacing: 12) {
                row("photo.fill", "صورة من هاتفي", "اختر صورة وابدأ التعديل", "") { app.pick() }
                row("camera.fill", "كاميرا", "صوّر الآن وعدّل مباشرة", "") { app.launch(Catalog.quick[0]) }
                row("rectangle.3.group.fill", "كولاج", "اجمع عدة صور في صورة واحدة", "") { app.launch(Catalog.quick[1]) }
                row("pencil.tip", "رسم جديد", "صفحة فارغة ترسم وتكتب عليها", "") { app.home(2) }
                row("wand.and.stars", "توليد صورة بالذكاء", "اكتب وصفاً والذكاء يرسمها", "من $0.0002") { app.go(2) }
                row("square.stack.3d.up.fill", "من أعمالي", "كمّل على صورة عدّلتها سابقاً", "") { app.home(3) }
            }
            .padding(.horizontal, Theme.pad)
            Spacer(minLength: 0)
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.height(610), .large])
    }

    private func row(_ icon: String, _ title: String, _ text: String, _ price: String, _ run: @escaping () -> Void) -> some View {
        Button {
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: run)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundColor(Theme.accent)
                    .frame(width: 50, height: 50)
                    .background(Theme.bg)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 17, weight: .bold)).foregroundColor(Theme.text)
                    Text(text).font(.system(size: 13)).foregroundColor(Theme.sub).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                if !price.isEmpty { PriceTag(text: price) }
            }
            .card(13)
        }
        .buttonStyle(PressStyle())
    }
}

struct SearchSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var focused: Bool

    private var results: [Launch] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return Catalog.everything }
        return Catalog.everything.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "بحث") { dismiss() }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
                TextField("ابحث عن أداة", text: $query)
                    .focused($focused)
                    .foregroundColor(Theme.text)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(Theme.tile)
            .clipShape(Capsule())
            .padding(.horizontal, Theme.pad)
            .padding(.bottom, 10)
            ScrollView {
                LazyVStack(spacing: 4) {
                    if results.isEmpty {
                        EmptyState(icon: "magnifyingglass", title: "لا توجد نتيجة", text: "جرّب كلمة ثانية.")
                            .padding(.top, 50)
                    }
                    ForEach(results) { item in
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.launch(item) }
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 19, weight: .medium))
                                    .foregroundColor(Theme.accent)
                                    .frame(width: 46, height: 46)
                                    .background(Theme.tile)
                                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                Text(item.title).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.text).lineLimit(1)
                                Spacer(minLength: 4)
                                PriceTag(text: item.price)
                            }
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, Theme.pad)
                .padding(.bottom, 30)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}

struct CatalogScreen: View {
    let section: CatalogSection
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: section.title) { dismiss() }
            ScrollView {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(section.items) { item in
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.launch(item) }
                        } label: {
                            PreviewCard(image: item.art(), title: item.title, price: item.price, fit: item.fit, split: item.split, badge: item.badge)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, Theme.pad)
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}

// MARK: - Settings

struct SettingsScreen: View {
    @ObservedObject private var works = Works.shared
    @AppStorage("appearance") private var appearance = 0
    @AppStorage(LaptopShare.key) private var laptopOn = true
    @AppStorage(LaptopShare.nameKey) private var deviceName = ""
    @State private var laptopIP = ""
    @State private var key = KeyStore.load()
    @State private var showKeySheet = false
    @State private var keySaved = !KeyStore.load().isEmpty || Shot.active
    @State private var note = ""
    @ObservedObject private var relay = RelayAgent.shared
    @AppStorage(RemoteShare.onKey) private var remoteOn = false
    @State private var relayInput = RemoteShare.relayURL
    @State private var accessCode = "665858"
    @State private var remoteNote = ""
    @State private var linking = false
    private let looks = ["تلقائي", "فاتح", "داكن"]

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "الإعدادات")
            ScrollView {
                VStack(spacing: 16) {
                    // Only when no key has reached this phone yet; otherwise there would be nowhere to add it.
                    if !keySaved { keyCard }
                    remoteCard
                    lookCard
                    Text("PhotoDoor 15.0")
                        .font(.footnote)
                        .foregroundColor(Theme.sub)
                        .padding(.top, 4)
                        // Hidden key editor: long-press the version only if the key ever needs changing.
                        .onLongPressGesture(minimumDuration: 1.2) {
                            key = KeyStore.load()
                            showKeySheet = true
                        }
                }
                .padding(.horizontal, Theme.pad)
                .padding(.top, 8)
                .padding(.bottom, Theme.barSpace)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.bg)
        .sheet(isPresented: $showKeySheet) { keySheet }
        .onAppear { keySaved = !KeyStore.load().isEmpty || Shot.active }
    }

    private var keySheet: some View {
        VStack(spacing: 16) {
            Text("مفتاح Picsart").font(.title3.bold()).foregroundColor(Theme.text)
            Text("المفتاح محفوظ ويتبع كل هواتفك. ما تحتاج تلمسه إلا إذا بدّلته.")
                .font(.footnote).foregroundColor(Theme.sub).multilineTextAlignment(.center)
            TextField("الصق المفتاح هنا", text: $key, axis: .vertical)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .lineLimit(1...3)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.tile))
                .foregroundColor(Theme.text)
                .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 10) {
                Button("حفظ") { KeyStore.save(key); showKeySheet = false }
                    .fontWeight(.bold).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.accent))
                Button("إغلاق") { showKeySheet = false }
                    .foregroundColor(Theme.text)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.tile))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .presentationDetents([.height(300)])
    }

    private func title(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundColor(Theme.accent)
            Text(text).foregroundColor(Theme.text)
        }
        .font(.system(size: 17, weight: .bold))
    }

    private var keyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("كود Picsart", "key.fill")
            SecureField("الصق الكود هنا", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundColor(Theme.text)
                .padding(13)
                .background(Theme.bg)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            HStack(spacing: 8) {
                SmallButton(title: "لصق", icon: "doc.on.clipboard") {
                    if let s = UIPasteboard.general.string {
                        key = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                SmallButton(title: "حفظ", icon: "checkmark") {
                    KeyStore.save(key)
                    note = key.isEmpty ? "تم حذف الكود" : "تم الحفظ ✓"
                    Haptic.done()
                }
                SmallButton(title: "حذف", icon: "trash") {
                    key = ""
                    KeyStore.save("")
                    note = "تم حذف الكود"
                }
            }
            if !note.isEmpty {
                Text(note).font(.footnote.weight(.semibold)).foregroundColor(Theme.accent)
            }
            Text("الكود يُحفظ داخل هذا الهاتف فقط. الأدوات المجانية تعمل بدون كود.")
                .font(.footnote)
                .foregroundColor(Theme.sub)
        }
        .card()
    }

    private var spendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("الرصيد", "creditcard.fill")
            HStack {
                Text("المصروف من هذا التطبيق")
                    .font(.system(size: 15))
                    .foregroundColor(Theme.text)
                Spacer(minLength: 4)
                Text(money(works.spent))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.text)
            }
            HStack(spacing: 8) {
                SmallButton(title: "صفّر العدّاد", icon: "arrow.counterclockwise") { works.resetSpend() }
                SmallButton(title: "حسابي في Picsart", icon: "safari") {
                    if let u = URL(string: "https://picsart.com/api-platform/dashboard/billing") {
                        UIApplication.shared.open(u)
                    }
                }
            }
            Text("الرصيد الحقيقي المتبقي تراه في حسابك في Picsart. الدفع مسبق: ما ينخصم أكثر مما شحنته.")
                .font(.footnote)
                .foregroundColor(Theme.sub)
        }
        .card()
    }

    private var laptopCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("صوري على اللابتوب", "laptopcomputer")
            Toggle(isOn: $laptopOn) {
                Text("تشغيل")
                    .font(.system(size: 15))
                    .foregroundColor(Theme.text)
            }
            .tint(Theme.accent)
            .onChange(of: laptopOn) { _ in
                LaptopShare.apply()
                laptopIP = localIP()
            }
            if laptopOn {
                VStack(alignment: .leading, spacing: 6) {
                    Text("افتح هذا العنوان في متصفح اللابتوب:")
                        .font(.footnote)
                        .foregroundColor(Theme.sub)
                    Text(ltr(laptopIP.isEmpty ? "لا يوجد واي فاي" : "http://" + laptopIP + ":8080"))
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .foregroundColor(Theme.text)
                    Text("الرمز: " + ltr("665858"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.accent)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("اسم هذا الجهاز (يظهر في قائمة الأجهزة على اللابتوب):")
                        .font(.footnote)
                        .foregroundColor(Theme.sub)
                    TextField("مثال: هاتف زكريا", text: $deviceName)
                        .foregroundColor(Theme.text)
                        .padding(12)
                        .background(Theme.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            Text("تعمل من أول فتح للتطبيق، على واي فاي البيت فقط، وبدون أي إذن إضافي. ثبّت التطبيق على كل أجهزتك، واختر بينها من صفحة اللابتوب.")
                .font(.footnote)
                .foregroundColor(Theme.sub)
        }
        .card()
        .onAppear { laptopIP = localIP() }
    }

    private func remoteField(_ placeholder: String, _ text: Binding<String>, ltr: Bool = false, secure: Bool = false) -> some View {
        Group {
            if secure {
                SecureField(placeholder, text: text)
            } else {
                TextField(placeholder, text: text)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .foregroundColor(Theme.text)
        .padding(12)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .environment(\.layoutDirection, ltr ? .leftToRight : .rightToLeft)
    }

    private var remoteCard: some View {
        let linked = !RemoteShare.token.isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            title("صوري خارج البيت", "globe")
            if linked {
                HStack {
                    Text("الحالة")
                        .font(.system(size: 15)).foregroundColor(Theme.text)
                    Spacer()
                    Text(relay.statusText)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(relay.status == .online ? Theme.accent : Theme.sub)
                }
                Toggle(isOn: $remoteOn) {
                    Text("تشغيل").font(.system(size: 15)).foregroundColor(Theme.text)
                }
                .tint(Theme.accent)
                .onChange(of: remoteOn) { on in
                    RemoteShare.isOn = on
                    if on { RelayAgent.shared.start() } else { RelayAgent.shared.stop() }
                }
                Text("اسم هذا الجهاز (يظهر على اللابتوب):")
                    .font(.footnote).foregroundColor(Theme.sub)
                remoteField("مثال: آيفون البيت", $deviceName)
                Text("مربوط بـ " + RemoteShare.relayURL)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(Theme.sub)
                    .lineLimit(1).truncationMode(.middle)
                    .environment(\.layoutDirection, .leftToRight)
                SmallButton(title: "تغيير الخادم أو الرمز", icon: "arrow.triangle.2.circlepath") {
                    RelayAgent.shared.stop()
                    RemoteShare.token = ""
                    relayInput = RemoteShare.relayURL
                    remoteNote = "اكتب رابط الخادم والرمز من جديد."
                }
            } else {
                Text("شغّل الخادم مرّة واحدة، بعدها اكتب رابطه هنا على كل آيفون.")
                    .font(.footnote).foregroundColor(Theme.sub)
                remoteField("رابط الخادم، مثال: https://…onrender.com", $relayInput, ltr: true)
                remoteField("رمز الدخول", $accessCode, ltr: true)
                remoteField("اسم هذا الجهاز، مثال: آيفون البيت", $deviceName)
                Button {
                    linkPhone()
                } label: {
                    Text(linking ? "جارٍ الربط…" : "ربط الهاتف والسماح بعرض صوره")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent))
                }
                .disabled(linking)
            }
            if !remoteNote.isEmpty {
                Text(remoteNote).font(.footnote.weight(.semibold)).foregroundColor(Theme.accent)
            }
            Text("يعمل من أي مكان عبر الإنترنت، مش بس شبكة البيت. لازم يكون التطبيق مفتوحاً أو شغّالاً بالخلفية على الآيفون.")
                .font(.footnote).foregroundColor(Theme.sub)
        }
        .card()
    }

    private func linkPhone() {
        let u = relayInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if u.isEmpty { remoteNote = "اكتب رابط الخادم أولاً."; return }
        linking = true
        remoteNote = "جارٍ الربط…"
        RelayAgent.shared.pair(relay: u, code: accessCode, name: deviceName) { ok, msg in
            linking = false
            remoteNote = msg
            if ok {
                relayInput = RemoteShare.relayURL
                remoteOn = true
                Haptic.done()
            }
        }
    }

    private var lookCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("المظهر", "circle.lefthalf.filled")
            HStack(spacing: 8) {
                ForEach(looks.indices, id: \.self) { i in
                    Button {
                        Haptic.pick()
                        appearance = i
                    } label: {
                        Text(looks[i])
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(appearance == i ? .white : Theme.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(appearance == i ? Theme.accent : Theme.bg)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
    }
}

// MARK: - Generate from text

struct GenerateScreen: View {
    @EnvironmentObject private var app: AppState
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
        ZStack {
            VStack(spacing: 0) {
                ScreenHeader(title: "توليد صورة")
                ScrollView {
                    VStack(spacing: 16) {
                        if let result = result { resultCard(result) }
                        promptCard
                        modelCard
                        PrimaryButton(title: "توليد", icon: "wand.and.stars") { generate() }
                            .disabled(busy)
                    }
                    .padding(.horizontal, Theme.pad)
                    .padding(.top, 8)
                    .padding(.bottom, Theme.barSpace)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            if busy { BusyOverlay(text: busyText) }
        }
        .background(Theme.bg)
        .alert("تنبيه", isPresented: $showError) {
            Button("حسناً", role: .cancel) {}
        } message: {
            Text(errorText)
        }
    }

    private func resultCard(_ image: UIImage) -> some View {
        VStack(spacing: 12) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            if !note.isEmpty {
                Text(note).font(.footnote.weight(.semibold)).foregroundColor(Theme.accent)
            }
            HStack(spacing: 10) {
                PrimaryButton(title: "فتح في المحرّر", icon: "slider.horizontal.3") { app.edit(image: image) }
                PrimaryButton(title: "حفظ", icon: "square.and.arrow.down") {
                    Task {
                        let ok = await PhotoSaver.save(image)
                        note = ok ? "تم الحفظ في الصور ✓" : "تعذّر الحفظ"
                        if ok { Haptic.done() }
                    }
                }
            }
        }
    }

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("صف الصورة").font(.system(size: 17, weight: .bold)).foregroundColor(Theme.text)
            TextField("مثال: A red sports car on a mountain road", text: $prompt, axis: .vertical)
                .lineLimit(3...6)
                .foregroundColor(Theme.text)
                .padding(13)
                .background(Theme.bg)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ideas, id: \.self) { idea in
                        Button { prompt = idea } label: {
                            Text(idea)
                                .font(.system(size: 13))
                                .foregroundColor(Theme.text)
                                .lineLimit(1)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(Theme.bg)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
            Text("الكتابة بالإنجليزية تعطي نتيجة أدق.")
                .font(.footnote).foregroundColor(Theme.sub)
        }
        .card()
    }

    private var modelCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("النموذج").font(.system(size: 17, weight: .bold)).foregroundColor(Theme.text)
            ForEach(AIModel.generators) { m in
                Button {
                    Haptic.pick()
                    model = m
                } label: {
                    ModelRow(model: m, selected: model == m)
                }
                .buttonStyle(.plain)
            }
            Text("المقاس").font(.system(size: 17, weight: .bold)).foregroundColor(Theme.text).padding(.top, 6)
            HStack(spacing: 8) {
                ForEach(ratios, id: \.self) { r in
                    Button {
                        Haptic.pick()
                        ratio = r
                    } label: {
                        Chip(title: r, selected: ratio == r)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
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
                note = "تم ✓"
                Haptic.done()
            } catch {
                busy = false
                errorText = error.localizedDescription
                showError = true
            }
        }
    }
}

struct ModelRow: View {
    let model: AIModel
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                .font(.system(size: 20))
                .foregroundColor(selected ? Theme.accent : Theme.sub)
            Text(model.title).foregroundColor(Theme.text).font(.system(size: 16, weight: .medium))
            Spacer(minLength: 4)
            PriceTag(text: model.price)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

// MARK: - Camera

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            parent.dismiss()
            if let image = image { parent.onImage(image) }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Collage

struct CollageScreen: View {
    let input: CollageInput
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var layout = 0
    @State private var ratio = 0
    @State private var gap = 1
    @State private var preview: UIImage?
    @State private var busy = false
    private let layouts = ["شبكة", "جنب بعض", "فوق بعض"]
    private let ratios: [(String, CGFloat)] = [("1:1", 1), ("4:5", 0.8), ("9:16", 0.5625), ("16:9", 1.7778)]
    private let gaps = ["بدون", "أبيض", "أسود"]

    private var key: String { "\(layout)-\(ratio)-\(gap)" }

    private func make(_ long: CGFloat) async -> UIImage {
        let images = input.images
        let l = layout, r = ratios[ratio].1, g = gap
        return await Task.detached(priority: .userInitiated) {
            FX.collage(images, layout: l, ratio: r, gap: g == 0 ? 0 : 0.012, color: g == 2 ? .black : .white, long: long)
        }.value
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "كولاج") { dismiss() }
            ZStack {
                Theme.tile
                if let preview = preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .padding(14)
                } else {
                    ProgressView().tint(Theme.accent)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .padding(.horizontal, Theme.pad)
            .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 12) {
                option("الشكل", layouts, $layout)
                option("المقاس", ratios.map { $0.0 }, $ratio)
                option("الفواصل", gaps, $gap)
                PrimaryButton(title: "فتح في المحرّر", icon: "slider.horizontal.3") {
                    if busy { return }
                    busy = true
                    Task {
                        let img = await make(2400)
                        busy = false
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.edit(image: img) }
                    }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, Theme.pad)
            .padding(.top, 16)
            .padding(.bottom, 16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .task(id: key) { preview = await make(900) }
    }

    private func option(_ title: String, _ items: [String], _ selection: Binding<Int>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(Theme.text)
                .frame(width: 64, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items.indices, id: \.self) { i in
                        Button {
                            Haptic.pick()
                            selection.wrappedValue = i
                        } label: {
                            Chip(title: items[i], selected: selection.wrappedValue == i)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
