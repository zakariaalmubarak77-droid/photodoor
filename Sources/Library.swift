import SwiftUI
import Photos
import UIKit

// MARK: - Photo library access

struct AlbumInfo: Identifiable {
    let id: String
    let title: String
    let count: Int
    let icon: String
    let collection: PHAssetCollection?
    let cover: PHAsset?
}

struct MonthSection: Identifiable {
    let id: Int
    let title: String
    let range: Range<Int>
}

enum PhotoAccess {
    case unknown, granted, denied
}

final class PhotoLib: ObservableObject {
    static let shared = PhotoLib()
    @Published var access: PhotoAccess = .unknown
    @Published var albums: [AlbumInfo] = []
    @Published var total = 0
    /// Goes up every time the library is read again, so open grids rebuild.
    @Published var version = 0
    private(set) var all: PHFetchResult<PHAsset>?

    private static let months = ["يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"]

    func request() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if status == .authorized || status == .limited {
                    self.access = .granted
                    self.reload()
                } else {
                    self.access = .denied
                }
            }
        }
    }

    static func imageOptions() -> PHFetchOptions {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        return o
    }

    func reload() {
        let r = PHAsset.fetchAssets(with: PhotoLib.imageOptions())
        all = r
        total = r.count
        version += 1
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let list = PhotoLib.buildAlbums()
            DispatchQueue.main.async { self?.albums = list }
        }
    }

    func fetch(_ album: AlbumInfo?) -> PHFetchResult<PHAsset> {
        if let c = album?.collection {
            return PHAsset.fetchAssets(in: c, options: PhotoLib.imageOptions())
        }
        return all ?? PHAsset.fetchAssets(with: PhotoLib.imageOptions())
    }

    private static func buildAlbums() -> [AlbumInfo] {
        var out: [AlbumInfo] = []
        func add(_ c: PHAssetCollection, title: String, icon: String) {
            let r = PHAsset.fetchAssets(in: c, options: imageOptions())
            if r.count == 0 { return }
            out.append(AlbumInfo(id: c.localIdentifier, title: title, count: r.count, icon: icon, collection: c, cover: r.firstObject))
        }
        let smart: [(PHAssetCollectionSubtype, String, String)] = [
            (.smartAlbumFavorites, "المفضلة", "heart.fill"),
            (.smartAlbumSelfPortraits, "سيلفي", "person.crop.square"),
            (.smartAlbumScreenshots, "لقطات الشاشة", "camera.viewfinder"),
            (.smartAlbumDepthEffect, "بورتريه", "cube.transparent"),
            (.smartAlbumPanoramas, "بانوراما", "pano"),
            (.smartAlbumLivePhotos, "لايف", "livephoto"),
            (.smartAlbumRecentlyAdded, "أضيفت مؤخراً", "clock")
        ]
        for (sub, title, icon) in smart {
            let res = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: sub, options: nil)
            res.enumerateObjects { c, _, _ in add(c, title: title, icon: icon) }
        }
        let user = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        user.enumerateObjects { c, _, _ in
            add(c, title: c.localizedTitle ?? "ألبوم", icon: "rectangle.stack")
        }
        return out
    }

    /// Month headers for a newest-first fetch result.
    static func sections(_ result: PHFetchResult<PHAsset>) -> [MonthSection] {
        var out: [MonthSection] = []
        let cal = Calendar(identifier: .gregorian)
        var currentKey = -1
        var start = 0
        var title = ""
        let n = result.count
        if n == 0 { return out }
        for i in 0..<n {
            let d = result.object(at: i).creationDate ?? Date(timeIntervalSince1970: 0)
            let comps = cal.dateComponents([.year, .month], from: d)
            let y = comps.year ?? 1970
            let m = comps.month ?? 1
            let key = y * 100 + m
            if key != currentKey {
                if currentKey != -1 {
                    out.append(MonthSection(id: currentKey * 100000 + start % 100000, title: title, range: start..<i))
                }
                currentKey = key
                start = i
                title = months[max(0, min(11, m - 1))] + " " + String(y)
            }
        }
        out.append(MonthSection(id: currentKey * 100000 + start % 100000, title: title, range: start..<n))
        return out
    }

    static func loadFull(_ asset: PHAsset, maxSide: CGFloat = 4096) async -> UIImage? {
        let img: UIImage? = await withCheckedContinuation { cont in
            var done = false
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.isNetworkAccessAllowed = true
            o.resizeMode = .exact
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: maxSide, height: maxSide), contentMode: .aspectFit, options: o) { image, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if degraded && image != nil { return }
                if done { return }
                done = true
                cont.resume(returning: image)
            }
        }
        guard let img = img else { return nil }
        return await Task.detached(priority: .userInitiated) { FX.normalized(img) }.value
    }
}

enum PhotoSaver {
    static func save(_ image: UIImage) async -> Bool {
        let enc = await Task.detached(priority: .userInitiated) { FX.encoded(image) }.value
        guard let e = enc else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, data: e.data, options: nil)
            }
            await MainActor.run {
                if PhotoLib.shared.access == .granted { PhotoLib.shared.reload() }
            }
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Thumbnails and grids

struct SquareImage: View {
    let image: UIImage?

    var body: some View {
        Theme.tile
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            .contentShape(Rectangle())
    }
}

struct Thumb: View {
    let asset: PHAsset
    var side: CGFloat = 320
    @State private var img: UIImage?

    var body: some View {
        SquareImage(image: img)
            .onAppear { load() }
    }

    private func load() {
        if img != nil { return }
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: o) { image, _ in
            if let image = image {
                DispatchQueue.main.async { img = image }
            }
        }
    }
}

/// What a photo grid shows. Real photos come from `PhotoLib.source`; `mock` is for simulator screenshots.
struct GridSource {
    let token: String
    let count: Int
    let cell: (Int) -> AnyView
    let sections: () -> [MonthSection]
    let pick: (Int) -> Void
    /// Full picture for one cell (used when several photos are chosen at once).
    let load: (Int) async -> UIImage?

    static func mock(_ count: Int, pick: @escaping (UIImage) -> Void) -> GridSource {
        let a = min(7, count), b = min(19, count)
        return GridSource(token: "mock-\(count)", count: count, cell: { AnyView(SquareImage(image: Art.sample($0))) }, sections: {
            var out = [MonthSection(id: 1, title: "ديسمبر 2026", range: 0..<a)]
            if b > a { out.append(MonthSection(id: 2, title: "نوفمبر 2026", range: a..<b)) }
            if count > b { out.append(MonthSection(id: 3, title: "أكتوبر 2026", range: b..<count)) }
            return out
        }, pick: { pick(Art.sample($0)) }, load: { Art.sample($0) })
    }
}

extension PhotoLib {
    func source(_ album: AlbumInfo?, pick: @escaping (PHAsset) -> Void) -> GridSource {
        let r = fetch(album)
        return GridSource(token: (album?.id ?? "all") + "-\(version)-\(r.count)", count: r.count, cell: { AnyView(Thumb(asset: r.object(at: $0))) }, sections: { PhotoLib.sections(r) }, pick: { pick(r.object(at: $0)) }, load: { await PhotoLib.loadFull(r.object(at: $0), maxSide: 1600) })
    }
}

struct PhotoGrid: View {
    let source: GridSource
    var bottomPad: CGFloat = 30
    /// When set, taps choose several photos (in order) instead of opening one.
    var selected: [Int]? = nil
    var onToggle: (Int) -> Void = { _ in }
    @State private var sections: [MonthSection] = []
    @State private var sectionsToken = ""
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    private var live: [MonthSection] { sectionsToken == source.token ? sections : [] }

    var body: some View {
        ScrollView {
            if source.count == 0 {
                EmptyState(icon: "photo.on.rectangle.angled", title: "لا توجد صور هنا")
                    .padding(.top, 80)
            } else if live.isEmpty {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(0..<min(source.count, 60), id: \.self) { i in
                        cell(i)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
            } else {
                LazyVGrid(columns: columns, spacing: 4, pinnedViews: [.sectionHeaders]) {
                    ForEach(live) { s in
                        Section {
                            ForEach(Array(s.range), id: \.self) { i in
                                cell(i)
                            }
                        } header: {
                            header(s)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, bottomPad)
            }
        }
        .task(id: source.token) {
            let token = source.token
            if sectionsToken == token { return }
            let make = source.sections
            let s = await Task.detached(priority: .userInitiated) { make() }.value
            sections = s
            sectionsToken = token
        }
    }

    private func header(_ s: MonthSection) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(s.title)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Theme.text)
            Spacer()
            Text(String(s.range.count))
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Theme.sub)
        }
        .padding(.horizontal, 6)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(Theme.bg.opacity(0.96))
    }

    @ViewBuilder
    private func cell(_ i: Int) -> some View {
        if i < source.count {
            let order = selected?.firstIndex(of: i)
            source.cell(i)
                .overlay(alignment: .topLeading) {
                    if let order = order {
                        Text(String(order + 1))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(width: 26, height: 26)
                            .background(Theme.accent)
                            .clipShape(Circle())
                            .padding(6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.accent, lineWidth: order == nil ? 0 : 3))
                .onTapGesture {
                    Haptic.tap()
                    if selected != nil { onToggle(i) } else { source.pick(i) }
                }
        }
    }
}

struct AccessGate<Content: View>: View {
    @ObservedObject private var lib = PhotoLib.shared
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            if Shot.active {
                content()
            } else {
                switch lib.access {
                case .unknown:
                    ProgressView().tint(Theme.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
                case .denied:
                    VStack(spacing: 18) {
                        EmptyState(icon: "lock.rectangle.stack", title: "لا يوجد إذن للصور", text: "افتح الإعدادات ← PhotoDoor ← الصور، واختر: وصول كامل.")
                        PrimaryButton(title: "فتح الإعدادات", icon: "gearshape.fill") {
                            if let u = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(u)
                            }
                        }
                        .frame(maxWidth: 240)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .granted:
                    content()
                }
            }
        }
        .onAppear {
            if lib.access == .unknown && !Shot.active { lib.request() }
        }
    }
}

// MARK: - Library tab

struct AlbumEntry: Identifiable {
    let id: String
    let title: String
    let count: Int
    let icon: String
    let info: AlbumInfo?
    var mock = 0

    static let samples: [AlbumEntry] = [
        AlbumEntry(id: "m1", title: "المفضلة", count: 42, icon: "heart.fill", info: nil, mock: 0),
        AlbumEntry(id: "m2", title: "سيلفي", count: 118, icon: "person.crop.square", info: nil, mock: 4),
        AlbumEntry(id: "m3", title: "لقطات الشاشة", count: 305, icon: "camera.viewfinder", info: nil, mock: 3),
        AlbumEntry(id: "m4", title: "رحلة الصيف", count: 64, icon: "rectangle.stack", info: nil, mock: 1),
        AlbumEntry(id: "m5", title: "العائلة", count: 230, icon: "rectangle.stack", info: nil, mock: 6),
        AlbumEntry(id: "m6", title: "أضيفت مؤخراً", count: 18, icon: "clock", info: nil, mock: 2)
    ]
}

struct LibraryScreen: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var lib = PhotoLib.shared
    @State private var mode = Shot.base == "albums" ? 1 : 0
    private let albumColumns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    private var entries: [AlbumEntry] {
        if Shot.active { return AlbumEntry.samples }
        return lib.albums.map { AlbumEntry(id: $0.id, title: $0.title, count: $0.count, icon: $0.icon, info: $0) }
    }

    private var allSource: GridSource {
        if Shot.active { return .mock(36) { app.edit(image: $0) } }
        return lib.source(nil) { app.edit(asset: $0) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScreenHeader(title: "صوري") {
                    Text(String(Shot.active ? 36 : lib.total) + " صورة")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Theme.sub)
                }
                TextTabs(titles: ["كل الصور", "الألبومات"], selection: $mode)
                AccessGate {
                    if mode == 0 {
                        PhotoGrid(source: allSource, bottomPad: Theme.barSpace)
                    } else {
                        albumsView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var albumsView: some View {
        ScrollView {
            if entries.isEmpty {
                EmptyState(icon: "rectangle.stack", title: "لا توجد ألبومات")
                    .padding(.top, 80)
            } else {
                LazyVGrid(columns: albumColumns, spacing: 22) {
                    ForEach(entries) { entry in
                        NavigationLink {
                            AlbumScreen(entry: entry)
                        } label: {
                            AlbumCard(entry: entry)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, Theme.pad)
                .padding(.top, 18)
                .padding(.bottom, Theme.barSpace)
            }
        }
    }
}

struct AlbumCard: View {
    let entry: AlbumEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            cover
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .overlay(alignment: .topLeading) {
                    Image(systemName: entry.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.accent)
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.92))
                        .clipShape(Circle())
                        .padding(9)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                Text(String(entry.count) + " صورة")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.sub)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var cover: some View {
        if let c = entry.info?.cover {
            Thumb(asset: c, side: 500)
        } else if entry.info == nil {
            SquareImage(image: Art.sample(entry.mock))
        } else {
            SquareImage(image: nil)
        }
    }
}

struct AlbumScreen: View {
    let entry: AlbumEntry
    @EnvironmentObject private var app: AppState
    @ObservedObject private var lib = PhotoLib.shared

    private var source: GridSource {
        if let info = entry.info { return lib.source(info) { app.edit(asset: $0) } }
        return .mock(18) { app.edit(image: $0) }
    }

    var body: some View {
        PhotoGrid(source: source, bottomPad: Theme.barSpace)
            .background(Theme.bg)
            .navigationTitle(entry.title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Picker sheet (choose one photo)

struct PhotoPickerSheet: View {
    let title: String
    /// Editor start code of the tool this photo is for ("ai:<id>" shows the tool and its price first).
    var start: String = ""
    let onPick: (PHAsset) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var lib = PhotoLib.shared
    @State private var album: AlbumInfo?

    private var source: GridSource {
        if Shot.active { return .mock(36) { _ in dismiss() } }
        return lib.source(album) { a in
            dismiss()
            onPick(a)
        }
    }

    private var tool: AITool? {
        start.hasPrefix("ai:") ? AITool.find(String(start.dropFirst(3))) : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: tool?.title ?? title, closeTitle: "إلغاء") { dismiss() }
            if let tool = tool { intro(tool) }
            if !lib.albums.isEmpty && !Shot.active { albumChips }
            AccessGate {
                PhotoGrid(source: source)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .sheetStyle()
    }

    private func intro(_ tool: AITool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: tool.icon)
                .font(.system(size: 22, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 52, height: 52)
                .background(Theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(tool.needsPrompt ? "اختر الصورة، ثم اكتب طلبك." : "اختر الصورة، والأداة تبدأ مباشرة.")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.text)
                Text("يُخصم السعر من رصيدك عند التنفيذ فقط.")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.sub)
            }
            Spacer(minLength: 4)
            PriceTag(text: tool.price)
        }
        .card(13)
        .padding(.horizontal, Theme.pad)
        .padding(.bottom, 10)
    }

    private var albumChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { album = nil } label: { Chip(title: "كل الصور", selected: album == nil) }
                ForEach(lib.albums.prefix(14)) { a in
                    Button { album = a } label: { Chip(title: a.title, selected: album?.id == a.id) }
                }
            }
            .padding(.horizontal, Theme.pad)
            .padding(.bottom, 10)
        }
    }
}

/// Choose several photos; they come back in the order they were tapped.
struct MultiPickerSheet: View {
    let title: String
    let maxCount: Int
    let onDone: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var lib = PhotoLib.shared
    @State private var chosen: [Int] = Shot.active ? [0, 1, 4] : []
    @State private var loading = false

    private var source: GridSource {
        if Shot.active { return .mock(36) { _ in } }
        return lib.source(nil) { _ in }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: title, closeTitle: "إلغاء") { dismiss() }
            Text("اختر من 2 إلى \(maxCount) صور بالترتيب اللي تبيه.")
                .font(.system(size: 14))
                .foregroundColor(Theme.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.pad)
                .padding(.bottom, 4)
            AccessGate {
                PhotoGrid(source: source, bottomPad: 100, selected: chosen) { i in
                    if let at = chosen.firstIndex(of: i) {
                        chosen.remove(at: at)
                    } else if chosen.count < maxCount {
                        chosen.append(i)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .bottom) {
            PrimaryButton(title: loading ? "تحميل…" : "التالي (\(chosen.count))", icon: "arrow.backward") { finish() }
                .disabled(chosen.count < 2 || loading)
                .opacity(chosen.count < 2 ? 0.45 : 1)
                .padding(.horizontal, 60)
                .padding(.bottom, 14)
        }
        .background(Theme.bg.ignoresSafeArea())
        .sheetStyle()
    }

    private func finish() {
        let src = source
        let list = chosen
        loading = true
        Task {
            var out: [UIImage] = []
            for i in list where i < src.count {
                if let img = await src.load(i) { out.append(img) }
            }
            loading = false
            if out.count >= 2 {
                dismiss()
                onDone(out)
            }
        }
    }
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
