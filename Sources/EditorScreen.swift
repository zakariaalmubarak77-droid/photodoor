import SwiftUI
import Photos
import UIKit

// MARK: - Zoomable canvas

struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let sv = UIScrollView()
        sv.minimumZoomScale = 1
        sv.maximumZoomScale = 6
        sv.showsHorizontalScrollIndicator = false
        sv.showsVerticalScrollIndicator = false
        sv.bouncesZoom = true
        sv.backgroundColor = .clear
        sv.delegate = context.coordinator
        sv.semanticContentAttribute = .forceLeftToRight
        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFit
        iv.frame = sv.bounds
        iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sv.addSubview(iv)
        context.coordinator.imageView = iv
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        tap.numberOfTapsRequired = 2
        sv.addGestureRecognizer(tap)
        return sv
    }

    func updateUIView(_ sv: UIScrollView, context: Context) {
        guard let iv = context.coordinator.imageView else { return }
        if iv.image !== image {
            sv.setZoomScale(1, animated: false)
            iv.image = image
            iv.frame = sv.bounds
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        @objc func doubleTap(_ g: UITapGestureRecognizer) {
            guard let sv = g.view as? UIScrollView else { return }
            sv.setZoomScale(sv.zoomScale > 1.01 ? 1 : 2.5, animated: true)
        }
    }
}

// MARK: - Prompt sheet for AI tools

struct PromptSheet: View {
    let tool: AITool
    let onStart: (String, AIModel, UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var model: AIModel
    @State private var second: UIImage?
    @State private var showPicker = false
    @State private var loadingSecond = false

    init(tool: AITool, onStart: @escaping (String, AIModel, UIImage?) -> Void) {
        self.tool = tool
        self.onStart = onStart
        _model = State(initialValue: tool.models[0])
    }

    private var ready: Bool {
        let hasText = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasText && (!tool.needsSecondImage || second != nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: tool.title, closeTitle: "إلغاء") { dismiss() }
            ScrollView {
                VStack(spacing: 14) {
                    if tool.needsSecondImage { secondCard }
                    promptCard
                    if tool.models.count > 1 { modelCard }
                    PrimaryButton(title: "ابدأ", icon: "sparkles") {
                        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        let m = model
                        let s = second
                        dismiss()
                        onStart(t, m, s)
                    }
                    .disabled(!ready)
                    .opacity(ready ? 1 : 0.4)
                }
                .padding(.horizontal, Theme.pad)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.bg.ignoresSafeArea())
        .sheetStyle()
        .sheet(isPresented: $showPicker) {
            PhotoPickerSheet(title: "الصورة الثانية") { asset in
                loadingSecond = true
                Task {
                    let img = await PhotoLib.loadFull(asset, maxSide: 2048)
                    second = img
                    loadingSecond = false
                }
            }
        }
    }

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tool.placeholder)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Theme.text)
            TextField("اكتب هنا…", text: $text, axis: .vertical)
                .lineLimit(3...6)
                .foregroundColor(Theme.text)
                .padding(13)
                .background(Theme.bg)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            ForEach(tool.suggestions, id: \.self) { s in
                Button { text = s } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "lightbulb").foregroundColor(Theme.accent)
                        Text(s)
                            .font(.system(size: 14))
                            .foregroundColor(Theme.text)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(11)
                    .background(Theme.bg)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(PressStyle())
            }
            Text("الكتابة بالإنجليزية تعطي نتيجة أدق.")
                .font(.footnote)
                .foregroundColor(Theme.sub)
        }
        .card()
    }

    private var modelCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("النموذج")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Theme.text)
            ForEach(tool.models) { m in
                Button {
                    Haptic.pick()
                    model = m
                } label: {
                    ModelRow(model: m, selected: model == m)
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private var secondCard: some View {
        Button { showPicker = true } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.bg)
                    if let second = second {
                        Image(uiImage: second).resizable().scaledToFill()
                    } else if loadingSecond {
                        ProgressView().tint(Theme.accent)
                    } else {
                        Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundColor(Theme.accent)
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(second == nil ? "اختر الصورة الثانية" : "تم اختيار الصورة الثانية")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Theme.text)
                    Text("الصورة المفتوحة هي رقم 1، وهذه رقم 2")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.sub)
                }
                Spacer(minLength: 0)
            }
            .card(12)
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - Editor data

struct AdjustParam: Identifiable {
    let id: Int
    let title: String
    let key: WritableKeyPath<FX.Adjust, Double>
    let range: ClosedRange<Double>

    static let all: [AdjustParam] = [
        AdjustParam(id: 0, title: "إضاءة", key: \.brightness, range: -0.4...0.4),
        AdjustParam(id: 1, title: "تباين", key: \.contrast, range: 0.6...1.6),
        AdjustParam(id: 2, title: "تشبّع", key: \.saturation, range: 0.0...2.0),
        AdjustParam(id: 3, title: "دفء", key: \.warmth, range: -1.0...1.0),
        AdjustParam(id: 4, title: "حدّة", key: \.sharpness, range: 0.0...1.0),
        AdjustParam(id: 5, title: "ظل الأطراف", key: \.vignette, range: 0.0...1.0),
        AdjustParam(id: 6, title: "تمويه", key: \.blur, range: 0.0...1.0)
    ]
}

enum Palette {
    static let colors: [UIColor] = [
        .white, .black,
        UIColor(red: 1.0, green: 0.25, blue: 0.25, alpha: 1),
        UIColor(red: 1.0, green: 0.78, blue: 0.20, alpha: 1),
        UIColor(red: 0.25, green: 0.85, blue: 0.45, alpha: 1),
        UIColor(red: 0.15, green: 0.60, blue: 1.0, alpha: 1),
        UIColor(red: 0.62, green: 0.40, blue: 1.0, alpha: 1),
        UIColor(red: 1.0, green: 0.45, blue: 0.75, alpha: 1)
    ]
    static let names = ["بيضاء", "سوداء", "حمراء", "صفراء", "خضراء", "زرقاء", "بنفسجية", "وردية"]
}

struct EditorCategory: Identifiable {
    let id: String
    let title: String
    let icon: String

    static let all: [EditorCategory] = [
        EditorCategory(id: "ai", title: "ذكاء", icon: "sparkles"),
        EditorCategory(id: "adjust", title: "ضبط", icon: "slider.horizontal.3"),
        EditorCategory(id: "filters", title: "فلاتر", icon: "camera.filters"),
        EditorCategory(id: "effects", title: "تأثيرات", icon: "wand.and.rays"),
        EditorCategory(id: "festive", title: "مناسبات", icon: "snowflake"),
        EditorCategory(id: "crop", title: "قص", icon: "crop.rotate"),
        EditorCategory(id: "background", title: "الخلفية", icon: "person.crop.rectangle"),
        EditorCategory(id: "text", title: "نص", icon: "textformat"),
        EditorCategory(id: "draw", title: "رسم", icon: "pencil.tip.crop.circle"),
        EditorCategory(id: "frame", title: "إطار", icon: "square.dashed")
    ]
}

// MARK: - Editor

struct EditorView: View {
    let request: EditorRequest
    @Environment(\.dismiss) private var dismiss

    @State private var original: UIImage?
    @State private var current: UIImage?
    @State private var history: [UIImage] = []
    @State private var showOriginal = false
    @State private var compareMode = false
    @State private var compareX: CGFloat = 0.5
    @State private var unsaved = false

    @State private var busy = false
    @State private var busyText = ""
    @State private var note = ""
    @State private var errorText = ""
    @State private var showError = false

    @State private var category = "ai"
    @State private var started = false

    @State private var adjust = FX.Adjust()
    @State private var adjustIndex = 0
    @State private var preview: UIImage?
    @State private var previewBase: UIImage?
    @State private var previewGen = 0

    @State private var filterThumbs: [String: UIImage] = [:]
    // A filter/effect replaces the previous one instead of stacking on it.
    @State private var lookBase: UIImage?
    @State private var lookID = ""

    @State private var textValue = ""
    @State private var textPos = CGPoint(x: 0.5, y: 0.5)
    @State private var textSize: Double = 0.09
    @State private var textColor = 0
    @State private var textBold = true
    @FocusState private var textFocused: Bool

    @State private var strokes: [FX.Stroke] = []
    @State private var live: [CGPoint] = []
    @State private var drawColor = 2
    @State private var drawWidth: Double = 0.012

    @State private var promptTool: AITool?
    @State private var share: ShareItem?

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                canvas
                if !note.isEmpty {
                    Text(note)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Theme.accent)
                        .padding(.vertical, 6)
                }
                panel
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(Theme.tile)
                categoryBar
            }
            if busy { BusyOverlay(text: busyText) }
        }
        .animation(.easeInOut(duration: 0.2), value: busy)
        .animation(.easeInOut(duration: 0.2), value: category)
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
        .task { await loadImage() }
        .alert("تنبيه", isPresented: $showError) {
            Button("حسناً", role: .cancel) {}
        } message: {
            Text(errorText)
        }
        .sheet(item: $promptTool) { tool in
            PromptSheet(tool: tool) { text, model, second in
                runAI(tool, model: model, prompt: text, second: second)
            }
        }
        .sheet(item: $share) { s in ShareSheet(items: [s.url]) }
    }

    // MARK: top bar

    private var topBar: some View {
        HStack(spacing: 14) {
            circle("xmark") { dismiss() }
            Spacer()
            circle("arrow.uturn.backward") { undo() }
                .disabled(history.isEmpty || busy)
                .opacity(history.isEmpty ? 0.35 : 1)
            compareButton
            circle("square.and.arrow.up") { shareImage() }
                .disabled(current == nil || busy)
            Button { save() } label: {
                Text("حفظ")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(Theme.accent)
                    .clipShape(Capsule())
            }
            .buttonStyle(PressStyle())
            .disabled(current == nil || busy)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var compareButton: some View {
        Button {
            guard original != nil, current != nil else { return }
            compareX = 0.5
            withAnimation(.easeInOut(duration: 0.15)) { compareMode.toggle() }
        } label: {
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 38, height: 38)
                .background(compareMode ? Theme.accent : Theme.tile2)
                .clipShape(Circle())
        }
        .buttonStyle(PressStyle())
        .disabled(current == nil || busy)
    }

    private func circle(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 38, height: 38)
                .background(Theme.tile2)
                .clipShape(Circle())
        }
        .buttonStyle(PressStyle())
    }

    // MARK: canvas

    private var shown: UIImage? {
        if showOriginal { return original }
        if category == "adjust", let p = preview { return p }
        return current
    }

    private var canvas: some View {
        GeometryReader { geo in
            ZStack {
                if compareMode, let before = original, let after = current {
                    compareSlider(before: before, after: after, box: geo.size)
                } else if let img = shown {
                    if (category == "text" || category == "draw") && !showOriginal {
                        overlayCanvas(img, geo.size)
                    } else {
                        ZoomableImage(image: img)
                    }
                } else {
                    ProgressView().tint(.white)
                }
                if showOriginal {
                    VStack {
                        Text("الأصل")
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.65))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                        Spacer()
                    }
                    .padding(.top, 10)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Before/after comparison: drag the divider to reveal the original on the
    /// left and the edited photo on the right. Free, on-device.
    private func compareSlider(before: UIImage, after: UIImage, box: CGSize) -> some View {
        let x = max(0, min(box.width, box.width * compareX))
        return ZStack {
            Image(uiImage: after).resizable().scaledToFit()
                .frame(width: box.width, height: box.height)
            Image(uiImage: before).resizable().scaledToFit()
                .frame(width: box.width, height: box.height)
                .mask(HStack(spacing: 0) {
                    Rectangle().frame(width: x)
                    Spacer(minLength: 0)
                })
            VStack {
                HStack {
                    cmpTag("قبل")
                    Spacer()
                    cmpTag("بعد")
                }
                Spacer()
            }
            .padding(12)
            Rectangle().fill(Color.white).frame(width: 2, height: box.height)
                .position(x: x, y: box.height / 2)
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.black)
                .frame(width: 36, height: 36)
                .background(Color.white)
                .clipShape(Circle())
                .shadow(color: Color.black.opacity(0.3), radius: 3)
                .position(x: x, y: box.height / 2)
        }
        .frame(width: box.width, height: box.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            compareX = min(1, max(0, v.location.x / box.width))
        })
    }

    private func cmpTag(_ s: String) -> some View {
        Text(s)
            .font(.caption).fontWeight(.semibold)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.black.opacity(0.6))
            .foregroundColor(.white)
            .clipShape(Capsule())
    }

    private func fitRect(_ image: CGSize, _ box: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0, box.width > 0, box.height > 0 else { return .zero }
        let k = min(box.width / image.width, box.height / image.height)
        let w = image.width * k
        let h = image.height * k
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }

    private func overlayCanvas(_ img: UIImage, _ box: CGSize) -> some View {
        let r = fitRect(img.size, box)
        return ZStack {
            Image(uiImage: img)
                .resizable()
                .frame(width: r.width, height: r.height)
                .position(x: r.midX, y: r.midY)
            if category == "text" {
                textOverlay(r)
            } else {
                drawOverlay(r)
            }
        }
        .frame(width: box.width, height: box.height)
    }

    private func textOverlay(_ r: CGRect) -> some View {
        let fontSize = max(8, CGFloat(textSize) * r.width)
        return ZStack {
            Text(textValue.isEmpty ? "اكتب نصك" : textValue)
                .font(.system(size: fontSize, weight: textBold ? .heavy : .regular))
                .foregroundColor(Color(Palette.colors[textColor]))
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.6), radius: fontSize * 0.12, x: 0, y: 1)
                .opacity(textValue.isEmpty ? 0.5 : 1)
                .frame(maxWidth: r.width * 0.96)
                .position(x: r.minX + textPos.x * r.width, y: r.minY + textPos.y * r.height)
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let x = min(max((v.location.x - r.minX) / r.width, 0.02), 0.98)
                    let y = min(max((v.location.y - r.minY) / r.height, 0.02), 0.98)
                    textPos = CGPoint(x: x, y: y)
                })
        }
    }

    private func drawOverlay(_ r: CGRect) -> some View {
        var all = strokes
        if !live.isEmpty {
            all.append(FX.Stroke(points: live, color: Palette.colors[drawColor], widthFraction: CGFloat(drawWidth)))
        }
        let list = all
        return Canvas { ctx, _ in
            for s in list {
                let pts = s.points.map { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + $0.y * r.height) }
                guard let first = pts.first else { continue }
                var path = Path()
                path.move(to: first)
                if pts.count == 1 { path.addLine(to: CGPoint(x: first.x + 0.1, y: first.y + 0.1)) }
                for p in pts.dropFirst() { path.addLine(to: p) }
                ctx.stroke(path, with: .color(Color(s.color)), style: StrokeStyle(lineWidth: max(1, s.widthFraction * r.width), lineCap: .round, lineJoin: .round))
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            let x = min(max((v.location.x - r.minX) / r.width, 0), 1)
            let y = min(max((v.location.y - r.minY) / r.height, 0), 1)
            live.append(CGPoint(x: x, y: y))
        }.onEnded { _ in
            if !live.isEmpty {
                strokes.append(FX.Stroke(points: live, color: Palette.colors[drawColor], widthFraction: CGFloat(drawWidth)))
                live = []
            }
        })
    }

    // MARK: category bar

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(EditorCategory.all) { c in
                    Button {
                        Haptic.pick()
                        select(c.id)
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: c.icon).font(.system(size: 20, weight: .medium))
                            Text(c.title).font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundColor(category == c.id ? Theme.accent : Theme.sub)
                        .frame(width: 66, height: 56)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
        }
        .background(Theme.bg)
        .disabled(busy || current == nil)
    }

    // MARK: panels

    @ViewBuilder
    private var panel: some View {
        switch category {
        case "adjust": adjustPanel
        case "filters": presetPanel(FX.presets, "فلتر…")
        case "effects": presetPanel(FX.effects, "تأثير…")
        case "festive": presetPanel(FX.festive, "مناسبة…")
        case "crop": cropPanel
        case "background": backgroundPanel
        case "text": textPanel
        case "draw": drawPanel
        case "frame": framePanel
        default: aiPanel
        }
    }

    private var aiPanel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(AITool.all) { tool in
                    Button { tapAI(tool) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: tool.icon)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundColor(Theme.accent)
                                .frame(width: 50, height: 50)
                                .background(Theme.tile2)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            Text(tool.title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            PriceTag(text: tool.price)
                        }
                        .frame(width: 92)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 8)
        }
    }

    private var adjustBinding: Binding<Double> {
        let key = AdjustParam.all[adjustIndex].key
        return Binding<Double>(get: {
            adjust[keyPath: key]
        }, set: { v in
            adjust[keyPath: key] = v
            schedulePreview()
        })
    }

    private var adjustPanel: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AdjustParam.all) { p in
                        Button { adjustIndex = p.id } label: {
                            Chip(title: p.title, selected: adjustIndex == p.id)
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            Slider(value: adjustBinding, in: AdjustParam.all[adjustIndex].range)
                .tint(Theme.accent)
                .padding(.horizontal, 18)
                .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 10) {
                pill("تلقائي", "wand.and.rays") {
                    resetAdjust()
                    runLocal("تحسين تلقائي…") { FX.autoEnhanced($0) }
                }
                pill("إعادة", "arrow.counterclockwise") { resetAdjust() }
                Spacer()
                applyButton("تطبيق", enabled: !adjust.isNeutral) { applyAdjust() }
            }
            .padding(.horizontal, 14)
        }
    }

    private func applyButton(_ title: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 9)
                .background(Theme.accent)
                .clipShape(Capsule())
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    private func presetPanel(_ list: [FX.Preset], _ busyTitle: String) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button { applyLook("", busyTitle) } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            Theme.tile2
                            Image(systemName: "circle.slash")
                                .font(.system(size: 22))
                                .foregroundColor(.white)
                        }
                        .frame(width: 68, height: 68)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(lookID.isEmpty ? Theme.accent : Color.clear, lineWidth: 3)
                        )
                        Text("بدون").font(.system(size: 11)).foregroundColor(.white)
                    }
                }
                .buttonStyle(PressStyle())
                ForEach(list) { p in
                    Button { applyLook(p.id, busyTitle) } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Theme.tile2
                                if let t = filterThumbs[p.id] {
                                    Image(uiImage: t).resizable().scaledToFill()
                                }
                            }
                            .frame(width: 68, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(lookID == p.id ? Theme.accent : Color.clear, lineWidth: 3)
                            )
                            Text(p.title).font(.system(size: 11)).foregroundColor(.white)
                        }
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 12)
        }
    }

    /// Applies one filter/effect on the photo as it was before any filter, so choices replace each other.
    private func applyLook(_ id: String, _ busyTitle: String) {
        guard let c = current, !busy else { return }
        let base = lookBase ?? c
        if id.isEmpty || id == lookID {
            if lookBase != nil {
                current = base
                if !history.isEmpty { history.removeLast() }
                lookBase = nil
                lookID = ""
                preview = nil
                note = ""
            }
            return
        }
        busy = true
        busyText = busyTitle
        note = ""
        Task {
            let out = await Task.detached(priority: .userInitiated) { FX.filtered(base, preset: id) }.value
            busy = false
            if lookBase == nil {
                history.append(base)
                if history.count > 6 { history.removeFirst() }
                lookBase = base
            }
            current = out
            lookID = id
            preview = nil
            unsaved = true
        }
    }

    private var cropPanel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                pill("تدوير", "rotate.right") { runLocal("تدوير…") { FX.rotated($0) } }
                pill("قلب", "arrow.left.arrow.right") { runLocal("قلب…") { FX.mirrored($0) } }
                cropPill("1:1", 1)
                cropPill("4:5", 4.0 / 5.0)
                cropPill("3:4", 3.0 / 4.0)
                cropPill("9:16", 9.0 / 16.0)
                cropPill("16:9", 16.0 / 9.0)
                cropPill("4:3", 4.0 / 3.0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private var backgroundPanel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                pill("إزالة", "scissors") { runLocalThrowing("إزالة الخلفية…") { try FX.cutout($0) } }
                pill("تمويه الخلفية", "camera.aperture") { runLocalThrowing("تمويه الخلفية…") { try FX.blurredBackground($0) } }
                ForEach(Backdrop.all) { b in
                    Button { applyBackdrop(b) } label: {
                        Image(uiImage: Art.swatch(b))
                            .resizable()
                            .frame(width: 36, height: 36)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(b.title)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private func applyBackdrop(_ b: Backdrop) {
        runLocalThrowing("تغيير الخلفية…") { img in
            let cut = FX.hasAlpha(img) ? img : try FX.cutout(img)
            return FX.onBackdrop(cut, b)
        }
    }

    private var textPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("اكتب النص", text: $textValue, axis: .vertical)
                    .lineLimit(1...3)
                    .focused($textFocused)
                    .padding(10)
                    .background(Theme.tile2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundColor(.white)
                Button { textBold.toggle() } label: {
                    Image(systemName: "bold")
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(textBold ? Theme.accent : Theme.tile2)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(.horizontal, 12)
            colorRow($textColor)
            HStack(spacing: 10) {
                Image(systemName: "textformat.size").foregroundColor(Theme.sub)
                Slider(value: $textSize, in: 0.03...0.3)
                    .tint(Theme.accent)
                    .environment(\.layoutDirection, .leftToRight)
                applyButton("تثبيت", enabled: !textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    textFocused = false
                    burnText()
                }
            }
            .padding(.horizontal, 14)
            Text("اسحب على الصورة لتحريك النص")
                .font(.system(size: 11))
                .foregroundColor(Theme.sub)
        }
    }

    private var drawPanel: some View {
        VStack(spacing: 8) {
            colorRow($drawColor)
            HStack(spacing: 10) {
                Image(systemName: "scribble").foregroundColor(Theme.sub)
                Slider(value: $drawWidth, in: 0.003...0.05)
                    .tint(Theme.accent)
                    .environment(\.layoutDirection, .leftToRight)
                pill("تراجع", "arrow.uturn.backward") {
                    if !strokes.isEmpty { strokes.removeLast() }
                }
                applyButton("تثبيت", enabled: !strokes.isEmpty) { burnStrokes() }
            }
            .padding(.horizontal, 14)
            HStack(spacing: 10) {
                pill("🪄 ممحاة سحرية — امسح المرسوم", "wand.and.stars") { eraseStrokes() }
                Spacer()
            }
            .padding(.horizontal, 14)
        }
    }

    private var framePanel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FrameOp.all) { f in
                    pill(f.title, f.icon) { runLocal(f.busy, f.run) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private func pill(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13))
                Text(title).font(.system(size: 13, weight: .medium))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(Theme.tile2)
            .clipShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }

    private func cropPill(_ title: String, _ ratio: CGFloat) -> some View {
        pill(title, "crop") { runLocal("قص…") { FX.cropped($0, ratio: ratio) } }
    }

    private func colorRow(_ selection: Binding<Int>) -> some View {
        HStack(spacing: 10) {
            ForEach(0..<Palette.colors.count, id: \.self) { i in
                Button { selection.wrappedValue = i } label: {
                    Circle()
                        .fill(Color(Palette.colors[i]))
                        .frame(width: 28, height: 28)
                        .overlay(Circle().stroke(selection.wrappedValue == i ? Theme.accent : Color.white.opacity(0.35), lineWidth: selection.wrappedValue == i ? 3 : 1))
                }
            }
        }
    }

    // MARK: loading / state

    private func loadImage() async {
        if current != nil { return }
        var img: UIImage?
        if let i = request.image {
            img = await Task.detached(priority: .userInitiated) { FX.resized(i, maxSide: 4096) }.value
        } else if let a = request.asset {
            img = await PhotoLib.loadFull(a)
        }
        guard let ready = img else {
            fail("تعذّر تحميل الصورة. إذا كانت في iCloud تأكد من الإنترنت.")
            return
        }
        original = ready
        current = ready
        if started { return }
        started = true
        let start = request.start
        if start.hasPrefix("panel:") {
            var id = String(start.dropFirst(6))
            if id == "status" { id = "frame" }
            select(id)
        } else if start.hasPrefix("ai:"), let tool = AITool.find(String(start.dropFirst(3))) {
            tapAI(tool)
        } else if start.hasPrefix("frame:"), let f = FrameOp.find(String(start.dropFirst(6))) {
            select("frame")
            runLocal(f.busy, f.run)
        } else if start.hasPrefix("filter:") {
            let id = String(start.dropFirst(7))
            select("filters")
            applyLook(id, "فلتر…")
        } else if start.hasPrefix("effect:") {
            let id = String(start.dropFirst(7))
            select("effects")
            applyLook(id, "تأثير…")
        } else if start.hasPrefix("festive:") {
            let id = String(start.dropFirst(8))
            select("festive")
            applyLook(id, "مناسبة…")
        } else if start.hasPrefix("backdrop:"), let b = Backdrop.find(String(start.dropFirst(9))) {
            select("background")
            applyBackdrop(b)
        } else if start == "bgop:cut" {
            select("background")
            runLocalThrowing("إزالة الخلفية…") { try FX.cutout($0) }
        } else if start == "bgop:blur" {
            select("background")
            runLocalThrowing("تمويه الخلفية…") { try FX.blurredBackground($0) }
        } else if start == "erase" {
            select("draw")
            note = "لوّن فوق الشي يلي بدك تشيلو، بعدين اضغط «امسح»"
        }
    }

    private func push(_ img: UIImage) {
        if let c = current {
            history.append(c)
            if history.count > 6 { history.removeFirst() }
        }
        current = img
        preview = nil
        unsaved = true
        lookBase = nil
        lookID = ""
        refreshDerived()
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        current = last
        preview = nil
        note = ""
        lookBase = nil
        lookID = ""
        refreshDerived()
    }

    private func select(_ id: String) {
        if category == id { return }
        category = id
        preview = nil
        lookBase = nil
        lookID = ""
        adjust = FX.Adjust()
        strokes = []
        live = []
        textFocused = false
        refreshDerived()
    }

    private func refreshDerived() {
        guard let c = current else { return }
        if category == "adjust" {
            previewBase = nil
            Task {
                let b = await Task.detached(priority: .userInitiated) { FX.resized(c, maxSide: 1200) }.value
                previewBase = b
            }
        }
        if category == "filters" || category == "effects" || category == "festive" {
            let list = category == "festive" ? FX.festive : (category == "effects" ? FX.effects : FX.presets)
            filterThumbs = [:]
            Task {
                let thumbs: [String: UIImage] = await Task.detached(priority: .userInitiated) {
                    let small = FX.resized(c, maxSide: 180)
                    var out: [String: UIImage] = [:]
                    for p in list { out[p.id] = FX.filtered(small, preset: p.id) }
                    return out
                }.value
                filterThumbs = thumbs
            }
        }
    }

    // MARK: adjust

    private func schedulePreview() {
        guard let base = previewBase else { return }
        previewGen += 1
        let gen = previewGen
        let a = adjust
        Task {
            let out = await Task.detached(priority: .userInitiated) { FX.adjusted(base, a) }.value
            if gen == previewGen && category == "adjust" {
                preview = a.isNeutral ? nil : out
            }
        }
    }

    private func resetAdjust() {
        adjust = FX.Adjust()
        previewGen += 1
        preview = nil
    }

    private func applyAdjust() {
        let a = adjust
        resetAdjust()
        runLocal("تطبيق…") { FX.adjusted($0, a) }
    }

    // MARK: text / draw

    private func burnText() {
        let text = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        let pos = textPos
        let size = CGFloat(textSize)
        let color = Palette.colors[textColor]
        let bold = textBold
        textValue = ""
        runLocal("إضافة النص…") { FX.withText($0, text: text, center: pos, fontFraction: size, color: color, bold: bold, shadow: true) }
    }

    private func burnStrokes() {
        let s = strokes
        if s.isEmpty { return }
        strokes = []
        runLocal("تثبيت الرسم…") { FX.withStrokes($0, strokes: s) }
    }

    /// Magic eraser: the strokes the owner painted mark what to delete. Bake them as a bright
    /// magenta mask, then let the edit model remove the covered objects and fill the background.
    private func eraseStrokes() {
        guard let c = current, !busy else { return }
        if strokes.isEmpty { return }
        if KeyStore.load().isEmpty { fail("تواصل مع المطوّر."); return }
        let mark = UIColor(red: 1, green: 0, blue: 1, alpha: 1)
        let masked = strokes.map { FX.Stroke(points: $0.points, color: mark, widthFraction: max($0.widthFraction, 0.03)) }
        let marked = FX.withStrokes(c, strokes: masked)
        strokes = []
        busy = true
        busyText = "محو…"
        note = ""
        let prompt = "The bright magenta (hot pink) brush marks in this image cover objects that must be deleted. Remove everything underneath the magenta marks and realistically reconstruct the area using the surrounding background, matching its lighting, texture, colors and perspective. Do not leave any magenta color or any trace of the removed objects. Keep the rest of the photo exactly the same. Output a clean, natural photo."
        Task {
            let progress: (String) -> Void = { t in DispatchQueue.main.async { busyText = t } }
            do {
                let result = try await Engine.shared.run(model: .editBanana, images: [marked], prompt: prompt, progress: progress)
                let cost = result.credits ?? 0
                busy = false
                push(result.image)
                unsaved = false
                Works.shared.addSpend(cost)
                Works.shared.add(image: result.image, title: "ممحاة سحرية", cost: cost)
                note = "تم ✓"
                Haptic.done()
            } catch {
                busy = false
                fail(error.localizedDescription)
            }
        }
    }

    // MARK: local ops

    private func runLocal(_ text: String, _ op: @escaping (UIImage) -> UIImage) {
        runLocalThrowing(text) { op($0) }
    }

    private func runLocalThrowing(_ text: String, _ op: @escaping (UIImage) throws -> UIImage) {
        guard let c = current, !busy else { return }
        busy = true
        busyText = text
        note = ""
        Task {
            let result: Result<UIImage, Error> = await Task.detached(priority: .userInitiated) {
                do { return .success(try op(c)) } catch { return .failure(error) }
            }.value
            busy = false
            switch result {
            case .success(let img): push(img)
            case .failure(let e): fail(e.localizedDescription)
            }
        }
    }

    // MARK: AI

    private func tapAI(_ tool: AITool) {
        if busy || current == nil { return }
        if KeyStore.load().isEmpty {
            fail("تواصل مع المطوّر.")
            return
        }
        if tool.needsPrompt {
            promptTool = tool
        } else {
            runAI(tool, model: tool.models[0], prompt: nil, second: nil)
        }
    }

    private func runAI(_ tool: AITool, model: AIModel, prompt: String?, second: UIImage?) {
        guard let c = current, !busy else { return }
        busy = true
        busyText = "تجهيز…"
        note = ""
        var images = [c]
        if let s = second { images.append(s) }
        let list = images
        Task {
            let progress: (String) -> Void = { text in
                DispatchQueue.main.async { busyText = text }
            }
            do {
                let result = try await callAI(tool, model: model, prompt: prompt, images: list, progress: progress)
                let cost = result.credits ?? 0
                busy = false
                push(result.image)
                unsaved = false
                Works.shared.addSpend(cost)
                Works.shared.add(image: result.image, title: tool.title, cost: cost)
                note = "تم ✓"
                Haptic.done()
            } catch {
                busy = false
                fail(error.localizedDescription)
            }
        }
    }

    private func callAI(_ tool: AITool, model: AIModel, prompt: String?, images: [UIImage], progress: @escaping (String) -> Void) async throws -> AIResult {
        var prompt = prompt
        if tool.id == "makeup", let p = prompt, !p.isEmpty {
            prompt = "Apply this makeup look to the person's face. Keep the same identity, hairstyle, clothes, pose and background; change only the makeup: " + p
        }
        if tool.id == "cartoon" {
            prompt = "Redraw this exact photo as a clean, high-quality cartoon / anime illustration. Keep the same people, faces, pose, clothes and composition clearly recognizable. Use smooth cel-shading, bold clean outlines and bright vibrant colors. Make it a flattering, polished stylization, not a rough sketch."
        }
        if tool.id == "colorize" {
            prompt = "Colorize this old black-and-white or faded photo with realistic, natural colors. Give lifelike skin tones and natural colors for clothing and the background, and restore faded contrast and detail. Keep every person and every detail exactly the same; only add natural color, do not change the composition or identities."
        }
        if tool.id == "beautify" {
            prompt = "Apply a subtle, natural beauty retouch to the face(s) in this photo: even out and smooth the skin while keeping realistic texture, gently reduce blemishes, lightly brighten the eyes and teeth, and improve the lighting. Keep the exact same identity, facial features, pose, hair, clothes and background. The result must look natural and real, never plastic or over-smoothed."
        }
        do {
            return try await Engine.shared.run(model: model, images: images, prompt: prompt, progress: progress)
        } catch {
            if tool.id == "bg", let p = prompt {
                let alt = "Replace the background with: " + p + ". Keep the main subject exactly unchanged."
                return try await Engine.shared.run(model: .changeBGAlt, images: images, prompt: alt, progress: progress)
            }
            throw error
        }
    }

    // MARK: save / share

    private func save() {
        guard let c = current, !busy else { return }
        busy = true
        busyText = "حفظ…"
        Task {
            let ok = await PhotoSaver.save(c)
            busy = false
            if ok {
                if unsaved {
                    Works.shared.add(image: c, title: "تعديل", cost: 0)
                    unsaved = false
                }
                note = "تم الحفظ في الصور ✓ (الأصلية لم تتغيّر)"
                Haptic.done()
            } else {
                fail("تعذّر الحفظ في الصور.")
            }
        }
    }

    private func shareImage() {
        guard let c = current, !busy else { return }
        busy = true
        busyText = "تجهيز…"
        Task {
            let url: URL? = await Task.detached(priority: .userInitiated) {
                guard let e = FX.encoded(c) else { return nil }
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("PhotoDoor-\(Int(Date().timeIntervalSince1970)).\(e.ext)")
                do { try e.data.write(to: u) } catch { return nil }
                return u
            }.value
            busy = false
            if let u = url { share = ShareItem(url: u) } else { fail("تعذّر تجهيز الصورة.") }
        }
    }

    private func fail(_ text: String) {
        errorText = text
        showError = true
    }
}
