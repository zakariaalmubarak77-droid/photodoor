import SwiftUI
import Photos
import UIKit

// MARK: - Library (pick a photo to edit)

struct PickedAsset: Identifiable {
    let id: String
    let asset: PHAsset
}

final class LibraryModel: ObservableObject {
    @Published var count = 0
    @Published var denied = false
    private(set) var assets: PHFetchResult<PHAsset>?

    func load() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if status == .authorized || status == .limited {
                    let o = PHFetchOptions()
                    o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                    let r = PHAsset.fetchAssets(with: .image, options: o)
                    self.assets = r
                    self.count = r.count
                    self.denied = false
                } else {
                    self.denied = true
                }
            }
        }
    }
}

struct LibraryView: View {
    @StateObject private var lib = LibraryModel()
    @State private var picked: PickedAsset?
    @State private var showSettings = false
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        NavigationStack {
            Group {
                if lib.denied {
                    VStack(spacing: 12) {
                        Text("لا يوجد إذن للصور")
                            .font(.headline)
                        Text("افتح الإعدادات، ثم PhotoDoor، ثم الصور، واختر: وصول كامل.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                } else if lib.count == 0 {
                    ProgressView()
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(0..<lib.count, id: \.self) { i in
                                if let a = lib.assets?.object(at: i) {
                                    Thumb(asset: a)
                                        .onTapGesture {
                                            picked = PickedAsset(id: a.localIdentifier, asset: a)
                                        }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("اختر صورة للتعديل")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "key.fill")
                    }
                }
            }
        }
        .onAppear { lib.load() }
        .fullScreenCover(item: $picked) { p in
            EditorView(asset: p.asset)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }
}

struct Thumb: View {
    let asset: PHAsset
    @State private var img: UIImage?

    var body: some View {
        Color(white: 0.12)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let img = img {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .onAppear { load() }
    }

    private func load() {
        if img != nil { return }
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 320, height: 320), contentMode: .aspectFill, options: o) { image, _ in
            if let image = image {
                DispatchQueue.main.async { img = image }
            }
        }
    }
}

// MARK: - Settings (paste the Picsart key)

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var key = KeyStore.load()
    @State private var saved = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("الصق الكود هنا", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("لصق من الحافظة") {
                        if let s = UIPasteboard.general.string {
                            key = s.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                    Button("حفظ") {
                        KeyStore.save(key)
                        saved = true
                    }
                    if saved {
                        Text(key.isEmpty ? "تم حذف الكود." : "تم الحفظ ✓")
                            .foregroundColor(.green)
                    }
                } header: {
                    Text("كود Picsart")
                } footer: {
                    Text("الكود يُحفظ داخل هذا الهاتف فقط.\nتحصل عليه من picsart.com/api-platform بعد التسجيل.\nالأدوات المجانية تعمل بدون كود.")
                }
                Section {
                    Button("حذف الكود", role: .destructive) {
                        key = ""
                        KeyStore.save("")
                        saved = true
                    }
                }
            }
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("إغلاق") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Editor

private final class Once {
    var done = false
}

private enum Panel {
    case none, adjust, filters, crop, background
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct EditorView: View {
    let asset: PHAsset
    @Environment(\.dismiss) private var dismiss

    @State private var original: UIImage?
    @State private var current: UIImage?
    @State private var preview: UIImage?
    @State private var history: [UIImage] = []
    @State private var showOriginal = false

    @State private var busy = false
    @State private var busyText = ""
    @State private var note = ""
    @State private var errorText = ""
    @State private var showError = false

    @State private var panel: Panel = .none
    @State private var brightness = 0.0
    @State private var contrast = 1.0
    @State private var saturation = 1.0
    @State private var warmth = 0.0

    @State private var showSettings = false
    @State private var showPrompt = false
    @State private var promptText = ""
    @State private var promptModel: AIModel = .editPicsart
    @State private var promptIsBackground = false
    @State private var share: ShareItem?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                canvas
                if !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundColor(.green)
                        .padding(.vertical, 4)
                }
                panelView
                toolBar
            }
            if busy {
                Color.black.opacity(0.55).ignoresSafeArea()
                VStack(spacing: 14) {
                    ProgressView().scaleEffect(1.4).tint(.white)
                    Text(busyText).foregroundColor(.white).font(.callout)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await loadImage() }
        .alert("تنبيه", isPresented: $showError) {
            Button("حسناً", role: .cancel) {}
        } message: {
            Text(errorText)
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showPrompt) { promptSheet }
        .sheet(item: $share) { s in ShareSheet(items: [s.url]) }
    }

    // MARK: top bar

    private var topBar: some View {
        HStack(spacing: 18) {
            Button("إغلاق") { dismiss() }
            Spacer()
            Button {
                undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(history.isEmpty || busy)
            Button {
                shareImage()
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .disabled(current == nil || busy)
            Button("حفظ") { save() }
                .fontWeight(.semibold)
                .disabled(current == nil || busy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .foregroundColor(.white)
    }

    // MARK: canvas

    private var canvas: some View {
        ZStack {
            if let shown = showOriginal ? original : (preview ?? current) {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
            if showOriginal {
                VStack {
                    Text("الأصل")
                        .font(.caption)
                        .padding(6)
                        .background(Color.black.opacity(0.6))
                        .foregroundColor(.white)
                        .cornerRadius(6)
                    Spacer()
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.15, maximumDistance: 80, perform: {}, onPressingChanged: { pressing in
            showOriginal = pressing
        })
    }

    // MARK: panels

    @ViewBuilder
    private var panelView: some View {
        switch panel {
        case .none:
            EmptyView()
        case .adjust:
            VStack(spacing: 6) {
                slider("إضاءة", $brightness, -0.4...0.4)
                slider("تباين", $contrast, 0.6...1.6)
                slider("ألوان", $saturation, 0.0...2.0)
                slider("دفء", $warmth, -1.0...1.0)
                HStack {
                    Button("إلغاء") { closePanel() }
                    Spacer()
                    Button("تطبيق") { applyAdjust() }.fontWeight(.semibold)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 6)
            }
            .foregroundColor(.white)
        case .filters:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(FX.presets) { p in
                        Button(p.title) { applyFilter(p.id) }
                            .buttonStyle(.bordered)
                            .tint(.white)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        case .crop:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    cropButton("1:1", 1)
                    cropButton("4:5", 4.0 / 5.0)
                    cropButton("3:4", 3.0 / 4.0)
                    cropButton("9:16", 9.0 / 16.0)
                    cropButton("16:9", 16.0 / 9.0)
                    cropButton("4:3", 4.0 / 3.0)
                    Button("تدوير") { runLocal("تدوير…") { FX.rotated($0) } }
                        .buttonStyle(.bordered).tint(.white)
                    Button("قلب") { runLocal("قلب…") { FX.mirrored($0) } }
                        .buttonStyle(.bordered).tint(.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        case .background:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Button("شفافة") { runLocalThrowing("إزالة الخلفية…") { try FX.cutout($0) } }
                        .buttonStyle(.bordered).tint(.white)
                    colorButton("أبيض", .white)
                    colorButton("أسود", .black)
                    colorButton("أزرق", UIColor(red: 0.16, green: 0.45, blue: 0.9, alpha: 1))
                    colorButton("أخضر", UIColor(red: 0.2, green: 0.7, blue: 0.4, alpha: 1))
                    colorButton("أحمر", UIColor(red: 0.85, green: 0.2, blue: 0.2, alpha: 1))
                    colorButton("رمادي", UIColor(white: 0.85, alpha: 1))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).font(.footnote).frame(width: 52, alignment: .leading)
            Slider(value: value, in: range, onEditingChanged: { editing in
                if !editing { updatePreview() }
            })
        }
        .padding(.horizontal, 16)
    }

    private func cropButton(_ title: String, _ ratio: CGFloat) -> some View {
        Button(title) { runLocal("قص…") { FX.cropped($0, ratio: ratio) } }
            .buttonStyle(.bordered)
            .tint(.white)
    }

    private func colorButton(_ title: String, _ color: UIColor) -> some View {
        Button(title) {
            runLocalThrowing("تغيير الخلفية…") { img in
                if FX.hasAlpha(img) {
                    return FX.onColor(img, color: color)
                }
                let cut = try FX.cutout(img)
                return FX.onColor(cut, color: color)
            }
        }
        .buttonStyle(.bordered)
        .tint(.white)
    }

    // MARK: tool bar

    private var toolBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Group {
                tool("تلقائي", "wand.and.rays", free: true) { runLocal("تحسين تلقائي…") { FX.autoEnhanced($0) } }
                tool("ضبط", "slider.horizontal.3", free: true) { openPanel(.adjust) }
                tool("فلاتر", "camera.filters", free: true) { openPanel(.filters) }
                tool("قص", "crop.rotate", free: true) { openPanel(.crop) }
                tool("الخلفية", "person.crop.rectangle", free: true) { openPanel(.background) }
                }
                Divider().frame(height: 44).background(Color.gray)
                Group {
                tool("جودة AI", "sparkles", free: false) { runAI(.enhance, prompt: nil) }
                tool("إزالة AI", "scissors", free: false) { runAI(.removeBG, prompt: nil) }
                tool("خلفية بالكتابة", "photo.on.rectangle", free: false) {
                    promptIsBackground = true
                    promptText = ""
                    showPrompt = true
                }
                tool("تعديل بالكتابة", "text.bubble", free: false) {
                    promptIsBackground = false
                    promptText = ""
                    showPrompt = true
                }
                tool("الكود", "key", free: true) { showSettings = true }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(Color(white: 0.08))
        .disabled(busy || current == nil)
    }

    private func tool(_ title: String, _ icon: String, free: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 20))
                Text(title).font(.system(size: 11))
            }
            .frame(width: 78, height: 56)
            .foregroundColor(free ? .white : .yellow)
            .background(Color(white: 0.16))
            .cornerRadius(10)
        }
    }

    // MARK: prompt sheet

    private var promptSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(promptIsBackground ? "مثال: شاطئ وقت الغروب" : "مثال: غيّر لون القميص إلى أحمر", text: $promptText, axis: .vertical)
                        .lineLimit(3...6)
                } header: {
                    Text(promptIsBackground ? "صف الخلفية الجديدة" : "اكتب التعديل المطلوب")
                } footer: {
                    Text("الكتابة بالإنجليزية تعطي نتيجة أدق غالباً.")
                }
                if !promptIsBackground {
                    Section {
                        Picker("النموذج", selection: $promptModel) {
                            ForEach(AIModel.editors) { m in
                                Text(m.title).tag(m)
                            }
                        }
                    } footer: {
                        Text("كل نموذج له سعر مختلف من رصيدك.")
                    }
                }
                Section {
                    Button("ابدأ") {
                        let text = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if text.isEmpty { return }
                        showPrompt = false
                        runAI(promptIsBackground ? .changeBG : promptModel, prompt: text)
                    }
                    .fontWeight(.semibold)
                }
            }
            .navigationTitle(promptIsBackground ? "خلفية بالكتابة" : "تعديل بالكتابة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("إلغاء") { showPrompt = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: actions

    private func loadImage() async {
        if current != nil { return }
        let asset = self.asset
        let img: UIImage? = await withCheckedContinuation { cont in
            let once = Once()
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.isNetworkAccessAllowed = true
            o.resizeMode = .exact
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 4096, height: 4096), contentMode: .aspectFit, options: o) { image, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if degraded && image != nil { return }
                if once.done { return }
                once.done = true
                cont.resume(returning: image)
            }
        }
        guard let img = img else {
            fail("تعذّر تحميل الصورة. إذا كانت في iCloud تأكد من الإنترنت.")
            return
        }
        let n = await Task.detached(priority: .userInitiated) { FX.normalized(img) }.value
        original = n
        current = n
    }

    private func push(_ img: UIImage) {
        if let c = current {
            history.append(c)
            if history.count > 6 { history.removeFirst() }
        }
        current = img
        preview = nil
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        current = last
        preview = nil
        note = ""
    }

    private func openPanel(_ p: Panel) {
        if panel == p { closePanel(); return }
        closePanel()
        panel = p
    }

    private func closePanel() {
        panel = .none
        preview = nil
        brightness = 0
        contrast = 1
        saturation = 1
        warmth = 0
    }

    private func updatePreview() {
        guard let c = current else { return }
        let b = brightness, k = contrast, s = saturation, w = warmth
        Task {
            let out = await Task.detached(priority: .userInitiated) {
                FX.adjusted(FX.resized(c, maxSide: 1400), brightness: b, contrast: k, saturation: s, warmth: w)
            }.value
            if panel == .adjust { preview = out }
        }
    }

    private func applyAdjust() {
        let b = brightness, k = contrast, s = saturation, w = warmth
        closePanel()
        runLocal("تطبيق…") { FX.adjusted($0, brightness: b, contrast: k, saturation: s, warmth: w) }
    }

    private func applyFilter(_ id: String) {
        runLocal("فلتر…") { FX.filtered($0, preset: id) }
    }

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

    private func runAI(_ model: AIModel, prompt: String?) {
        guard let c = current, !busy else { return }
        if KeyStore.load().isEmpty {
            showSettings = true
            return
        }
        closePanel()
        busy = true
        busyText = "تجهيز…"
        note = ""
        Task {
            do {
                let r = try await PicsartClient.shared.run(model: model, image: c, prompt: prompt) { text in
                    DispatchQueue.main.async { busyText = text }
                }
                busy = false
                push(r.image)
                if let cr = r.credits {
                    note = "تم ✓  الرصيد المستخدم: " + String(format: "%g", cr)
                } else {
                    note = "تم ✓"
                }
            } catch {
                busy = false
                fail(error.localizedDescription)
            }
        }
    }

    private func save() {
        guard let c = current, !busy else { return }
        busy = true
        busyText = "حفظ…"
        Task {
            let enc = await Task.detached(priority: .userInitiated) { FX.encoded(c) }.value
            guard let e = enc else {
                busy = false
                fail("تعذّر تجهيز الصورة للحفظ.")
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let req = PHAssetCreationRequest.forAsset()
                    req.addResource(with: .photo, data: e.data, options: nil)
                }
                busy = false
                note = "تم الحفظ في الصور ✓ (الأصلية لم تتغيّر)"
            } catch {
                busy = false
                fail("تعذّر الحفظ: " + error.localizedDescription)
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
