import SwiftUI
import UIKit

struct WorkItem: Codable, Identifiable, Hashable {
    let id: String
    let date: Date
    let title: String
    let cost: Double
    let ext: String
}

/// Everything the app produced: stored inside the app, on this phone only.
final class Works: ObservableObject {
    static let shared = Works()
    @Published private(set) var items: [WorkItem] = []
    @Published private(set) var spent: Double = 0

    private let dir: URL
    private let indexURL: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("works", isDirectory: true)
        indexURL = docs.appendingPathComponent("works.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: indexURL),
           let list = try? JSONDecoder().decode([WorkItem].self, from: d) {
            items = list
        }
        spent = UserDefaults.standard.double(forKey: "spent")
    }

    func fileURL(_ item: WorkItem) -> URL { dir.appendingPathComponent(item.id + "." + item.ext) }
    func thumbURL(_ item: WorkItem) -> URL { dir.appendingPathComponent(item.id + "_t.jpg") }

    func addSpend(_ value: Double) {
        guard value > 0 else { return }
        spent += value
        UserDefaults.standard.set(spent, forKey: "spent")
    }

    func resetSpend() {
        spent = 0
        UserDefaults.standard.set(0.0, forKey: "spent")
    }

    /// Call from any thread. Encoding and writing happen in the background.
    func add(image: UIImage, title: String, cost: Double) {
        DispatchQueue.global(qos: .utility).async {
            guard let enc = FX.encoded(image) else { return }
            let item = WorkItem(id: UUID().uuidString, date: Date(), title: title, cost: cost, ext: enc.ext)
            do {
                try enc.data.write(to: self.fileURL(item))
                if let t = FX.resized(image, maxSide: 480).jpegData(compressionQuality: 0.8) {
                    try? t.write(to: self.thumbURL(item))
                }
            } catch {
                return
            }
            DispatchQueue.main.async {
                self.items.insert(item, at: 0)
                self.persist()
            }
        }
    }

    func delete(_ item: WorkItem) {
        try? FileManager.default.removeItem(at: fileURL(item))
        try? FileManager.default.removeItem(at: thumbURL(item))
        items.removeAll { $0.id == item.id }
        persist()
    }

    func thumbnail(_ item: WorkItem) -> UIImage? {
        UIImage(contentsOfFile: thumbURL(item).path) ?? UIImage(contentsOfFile: fileURL(item).path)
    }

    func image(_ item: WorkItem) -> UIImage? {
        UIImage(contentsOfFile: fileURL(item).path)
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(items) {
            try? d.write(to: indexURL)
        }
    }
}

struct WorkThumb: View {
    let item: WorkItem
    @State private var img: UIImage?

    var body: some View {
        SquareImage(image: img)
            .onAppear {
                if img != nil { return }
                let it = item
                DispatchQueue.global(qos: .userInitiated).async {
                    let t = Works.shared.thumbnail(it)
                    DispatchQueue.main.async { img = t }
                }
            }
    }
}

/// The "أعمالي" tab of the home screen.
struct WorksContent: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var works = Works.shared
    @State private var selected: WorkItem?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    var body: some View {
        VStack(spacing: 22) {
            HStack(spacing: 12) {
                stat("عدد الأعمال", String(works.items.count), "square.stack.3d.up.fill")
                stat("المصروف", money(works.spent), "creditcard.fill")
            }
            .padding(.horizontal, Theme.pad)
            if works.items.isEmpty {
                EmptyState(icon: "sparkles.rectangle.stack", title: "لا توجد أعمال بعد", text: "كل صورة تعدّلها أو تولّدها تُحفظ هنا تلقائياً.")
                    .padding(.top, 50)
            } else {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(works.items) { item in
                        WorkThumb(item: item)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .onTapGesture {
                                Haptic.tap()
                                selected = item
                            }
                    }
                }
                .padding(.horizontal, 14)
            }
        }
        .sheet(item: $selected) { item in
            WorkDetail(item: item) { image in
                selected = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    app.edit(image: image)
                }
            }
        }
    }

    private func stat(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .medium))
                .foregroundColor(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Theme.bg)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).foregroundColor(Theme.sub).lineLimit(1)
                Text(value).font(.system(size: 19, weight: .bold, design: .rounded)).foregroundColor(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .card(13)
    }
}

struct WorkDetail: View {
    let item: WorkItem
    let onEdit: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var share: ShareItem?
    @State private var note = ""

    private var dateText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "yyyy-MM-dd  HH:mm"
        return f.string(from: item.date)
    }

    var body: some View {
        VStack(spacing: 14) {
            SheetHeader(title: item.title) { dismiss() }
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    .padding(.horizontal, Theme.pad)
                    .frame(maxHeight: .infinity)
            } else {
                ProgressView().tint(Theme.accent).frame(maxHeight: .infinity)
            }
            VStack(spacing: 4) {
                Text(dateText + (item.cost > 0 ? "   •   " + money(item.cost) : ""))
                    .font(.footnote)
                    .foregroundColor(Theme.sub)
                    .environment(\.layoutDirection, .leftToRight)
                if !note.isEmpty {
                    Text(note).font(.footnote.weight(.semibold)).foregroundColor(Theme.accent)
                }
            }
            HStack(spacing: 10) {
                action("تعديل", "slider.horizontal.3") {
                    if let image = image { onEdit(image) }
                }
                action("حفظ", "square.and.arrow.down") { saveToPhotos() }
                action("مشاركة", "square.and.arrow.up") {
                    share = ShareItem(url: Works.shared.fileURL(item))
                }
                action("حذف", "trash") {
                    Works.shared.delete(item)
                    dismiss()
                }
            }
            .padding(.horizontal, Theme.pad)
            .padding(.bottom, 18)
        }
        .background(Theme.bg.ignoresSafeArea())
        .sheetStyle()
        .sheet(item: $share) { s in ShareSheet(items: [s.url]) }
        .onAppear {
            let it = item
            DispatchQueue.global(qos: .userInitiated).async {
                let img = Works.shared.image(it)
                DispatchQueue.main.async { image = img }
            }
        }
    }

    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium)).foregroundColor(Theme.accent)
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.text)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }

    private func saveToPhotos() {
        guard let image = image else { return }
        Task {
            let ok = await PhotoSaver.save(image)
            note = ok ? "تم الحفظ في الصور ✓" : "تعذّر الحفظ"
            if ok { Haptic.done() }
        }
    }
}
