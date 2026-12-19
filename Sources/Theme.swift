import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// One accent colour, white background, very light grey tiles. Every colour has a dark-mode twin.
enum Theme {
    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { t in UIColor(hex: t.userInterfaceStyle == .dark ? dark : light) })
    }

    static let accent = dyn(0xB128C7, 0xCB4FDF)
    static let bg = dyn(0xFFFFFF, 0x0C0C0E)
    static let tile = dyn(0xF4F4F6, 0x1B1B1F)
    static let tile2 = dyn(0xE9E9EE, 0x2B2B31)
    static let text = dyn(0x111114, 0xF4F4F6)
    static let sub = dyn(0x85858E, 0x9B9BA4)
    static let line = dyn(0xE7E7EB, 0x2B2B30)

    static let pad: CGFloat = 20
    static let radius: CGFloat = 20
    /// Space the floating bottom bar covers at the end of every scrolling screen.
    static let barSpace: CGFloat = 108
}

enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func pick() { UISelectionFeedbackGenerator().selectionChanged() }
    static func done() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

struct PressStyle: ButtonStyle {
    var haptic = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { pressed in
                if pressed && haptic { Haptic.tap() }
            }
    }
}

extension View {
    func card(_ padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    func sheetStyle() -> some View {
        self
            .environment(\.layoutDirection, .rightToLeft)
            .tint(Theme.accent)
    }
}

// MARK: - Headers and tabs

struct ScreenHeader<Trailing: View>: View {
    let title: String
    let trailing: () -> Trailing

    init(title: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title)
                .font(.system(size: 30, weight: .heavy))
                .foregroundColor(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            HStack(spacing: 20) { trailing() }
        }
        .padding(.horizontal, Theme.pad)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

struct HeaderIcon: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 21, weight: .medium))
                .foregroundColor(Theme.text)
                .frame(width: 30, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

struct SheetHeader: View {
    let title: String
    var closeTitle = "إغلاق"
    let close: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(Theme.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Theme.text)
                    .frame(width: 34, height: 34)
                    .background(Theme.tile)
                    .clipShape(Circle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(closeTitle)
        }
        .padding(.horizontal, Theme.pad)
        .padding(.top, 22)
        .padding(.bottom, 12)
    }
}

/// Horizontal text tabs; the selected one is accent-coloured with a line under it.
struct TextTabs: View {
    let titles: [String]
    @Binding var selection: Int
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 26) {
            ForEach(titles.indices, id: \.self) { i in
                Button {
                    Haptic.pick()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { selection = i }
                } label: {
                    VStack(spacing: 8) {
                        Text(titles[i])
                            .font(.system(size: 17, weight: selection == i ? .bold : .medium))
                            .foregroundColor(selection == i ? Theme.accent : Theme.sub)
                            .lineLimit(1)
                        ZStack {
                            Capsule().fill(Color.clear).frame(height: 3)
                            if selection == i {
                                Capsule().fill(Theme.accent).frame(height: 3)
                                    .matchedGeometryEffect(id: "line", in: ns)
                            }
                        }
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.pad)
        .padding(.top, 4)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }
}

struct SectionHeader: View {
    let title: String
    var more: String = ""
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            if !more.isEmpty {
                Button(action: action) {
                    Text(more)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.accent)
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, Theme.pad)
    }
}

/// A horizontally scrolling row that starts at the page margin.
struct HRow<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: spacing) { content() }
                .padding(.horizontal, Theme.pad)
        }
    }
}

// MARK: - Small pieces

struct PriceTag: View {
    let text: String
    var onImage = false

    private var free: Bool { text == "مجاني" }

    var body: some View {
        Text(ltr(text))
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundColor(free ? (onImage ? Color.black : Theme.sub) : Color.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(free ? (onImage ? Color.white.opacity(0.92) : Theme.tile2) : Theme.accent)
            .clipShape(Capsule())
    }
}

/// Light grey rounded square with an accent icon, name under it.
struct QuickTile: View {
    let icon: String
    let title: String

    var body: some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.tile)
                .frame(width: 74, height: 74)
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.line, lineWidth: 1))
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 27, weight: .medium))
                        .foregroundColor(Theme.accent)
                )
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(width: 78)
    }
}

/// Picture card with a name under it and the price on the picture.
struct PreviewCard: View {
    let image: UIImage
    let title: String
    var price: String = ""
    var width: CGFloat? = nil
    var ratio: CGFloat = 1
    var fit = false
    var split = false
    var badge = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            picture
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var picture: some View {
        Theme.tile
            .aspectRatio(ratio, contentMode: .fit)
            .frame(width: width)
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: fit ? .fit : .fill)
                    .padding(fit ? 14 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(alignment: .top) {
                if split {
                    HStack {
                        label("قبل")
                        Spacer()
                        label("بعد")
                    }
                    .padding(8)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !price.isEmpty {
                    PriceTag(text: price, onImage: true).padding(9)
                } else if !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .frame(minWidth: 34, minHeight: 34)
                        .background(Color.black.opacity(0.72))
                        .clipShape(Circle())
                        .padding(9)
                }
            }
    }

    private func label(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.45))
            .clipShape(Capsule())
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if !icon.isEmpty {
                    Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                }
                Text(title).font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .padding(.horizontal, 10)
            .background(Theme.accent)
            .clipShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct SmallButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.accent)
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.text).lineLimit(1)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(Theme.bg)
            .clipShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct Chip: View {
    let title: String
    let selected: Bool

    var body: some View {
        Text(title)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(selected ? .white : Theme.text)
            .lineLimit(1)
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
            .background(selected ? Theme.accent : Theme.tile2)
            .clipShape(Capsule())
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    var text: String = ""

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .medium))
                .foregroundColor(Theme.accent)
                .frame(width: 84, height: 84)
                .background(Theme.tile)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Theme.text)
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.sub)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity)
    }
}

struct BusyOverlay: View {
    let text: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().scaleEffect(1.3).tint(Theme.accent)
                Text(text).foregroundColor(Theme.text).font(.system(size: 15, weight: .medium))
            }
            .padding(26)
            .background(Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
        .transition(.opacity)
    }
}

/// Keeps "$0.01" reading left-to-right when it sits inside Arabic text.
func ltr(_ s: String) -> String {
    guard let i = s.firstIndex(where: { $0 == "$" || $0 == "~" }) else { return s }
    return String(s[..<i]) + "\u{2066}" + String(s[i...]) + "\u{2069}"
}

func money(_ value: Double) -> String {
    if value == 0 { return ltr("$0") }
    if value < 0.01 { return ltr(String(format: "$%.4f", value)) }
    return ltr(String(format: "$%.2f", value))
}
