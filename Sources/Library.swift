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
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Thumbnails and grids

struct Thumb: View {
    let asset: PHAsset
    var side: CGFloat = 320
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
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: o) { image, _ in
            if let image = image {
                DispatchQueue.main.async { img = image }
            }
        }
    }
}

struct AssetGrid: View {
    let result: PHFetchResult<PHAsset>
    let onPick: (PHAsset) -> Void
    @State private var sections: [MonthSection] = []
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        ScrollView {
            if result.count == 0 {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 44))
                        .foregroundColor(Theme.sub)
                    Text("لا توجد صور هنا")
                        .foregroundColor(Theme.sub)
                }
                .padding(.top, 80)
            } else if sections.isEmpty {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(0..<min(result.count, 60), id: \.self) { i in
                        cell(i)
                    }
                }
            } else {
                LazyVGrid(columns: columns, spacing: 2, pinnedViews: [.sectionHeaders]) {
                    ForEach(sections) { s in
                        Section {
                            ForEach(Array(s.range), id: \.self) { i in
                                cell(i)
                            }
                        } header: {
                            HStack {
                                Text(s.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.white)
                                Spacer()
                                Text(String(s.range.count))
                                    .font(.system(size: 12))
                                    .foregroundColor(Theme.sub)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Theme.bg.opacity(0.94))
                        }
                    }
                }
            }
        }
        .task {
            if !sections.isEmpty { return }
            let r = result
            let s = await Task.detached(priority: .userInitiated) { PhotoLib.sections(r) }.value
            sections = s
        }
    }

    private func cell(_ i: Int) -> some View {
        let a = result.object(at: i)
        return Thumb(asset: a)
            .onTapGesture { onPick(a) }
    }
}

struct AccessGate<Content: View>: View {
    @ObservedObject private var lib = PhotoLib.shared
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            switch lib.access {
            case .unknown:
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .denied:
                VStack(spacing: 12) {
                    Image(systemName: "lock.rectangle.stack")
                        .font(.system(size: 44))
                        .foregroundColor(Theme.sub)
                    Text("لا يوجد إذن للصور")
                        .font(.headline)
                        .foregroundColor(.white)
                    Text("افتح الإعدادات ← PhotoDoor ← الصور، واختر: وصول كامل.")
                        .font(.footnote)
                        .foregroundColor(Theme.sub)
                        .multilineTextAlignment(.center)
                    Button("فتح الإعدادات") {
                        if let u = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(u)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                }
                .padding(30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .granted:
                content()
            }
        }
        .onAppear {
            if lib.access == .unknown && (!Shot.active || Shot.name == "library" || Shot.name == "albums") { lib.request() }
        }
    }
}

// MARK: - Library tab

struct LibraryScreen: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var lib = PhotoLib.shared
    @State private var mode = Shot.name == "albums" ? 1 : 0
    private let albumColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                AccessGate {
                    VStack(spacing: 0) {
                        HStack(spacing: 8) {
                            Button { mode = 0 } label: { Chip(title: "كل الصور", selected: mode == 0) }
                            Button { mode = 1 } label: { Chip(title: "الألبومات", selected: mode == 1) }
                            Spacer()
                            Text(String(lib.total) + " صورة")
                                .font(.system(size: 12))
                                .foregroundColor(Theme.sub)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        if mode == 0 {
                            AssetGrid(result: lib.fetch(nil)) { a in app.edit(asset: a) }
                        } else {
                            albumsView
                        }
                    }
                }
            }
            .navigationTitle("الصور")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var albumsView: some View {
        ScrollView {
            if lib.albums.isEmpty {
                Text("لا توجد ألبومات")
                    .foregroundColor(Theme.sub)
                    .padding(.top, 60)
            } else {
                LazyVGrid(columns: albumColumns, spacing: 14) {
                    ForEach(lib.albums) { album in
                        NavigationLink {
                            AlbumScreen(album: album)
                        } label: {
                            AlbumCard(album: album)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(14)
            }
        }
    }
}

struct AlbumCard: View {
    let album: AlbumInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if let c = album.cover {
                    Thumb(asset: c, side: 500)
                } else {
                    Theme.card2.aspectRatio(1, contentMode: .fit)
                }
                Image(systemName: album.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(7)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Circle())
                    .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(album.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
            Text(String(album.count))
                .font(.system(size: 12))
                .foregroundColor(Theme.sub)
        }
    }
}

struct AlbumScreen: View {
    let album: AlbumInfo
    @EnvironmentObject private var app: AppState

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            AssetGrid(result: PhotoLib.shared.fetch(album)) { a in app.edit(asset: a) }
        }
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Picker sheet (choose one photo)

struct PhotoPickerSheet: View {
    let title: String
    let onPick: (PHAsset) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                AccessGate {
                    AssetGrid(result: PhotoLib.shared.fetch(nil)) { a in
                        dismiss()
                        onPick(a)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("إلغاء") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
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
