import SwiftUI

enum Theme {
    static let bg = Color(red: 0.035, green: 0.035, blue: 0.055)
    static let card = Color(red: 0.09, green: 0.09, blue: 0.125)
    static let card2 = Color(red: 0.14, green: 0.14, blue: 0.185)
    static let line = Color.white.opacity(0.08)
    static let sub = Color(white: 0.62)
    static let accent = Color(red: 0.45, green: 0.40, blue: 1.0)
    static let accent2 = Color(red: 0.05, green: 0.80, blue: 0.86)
    static let gold = Color(red: 1.0, green: 0.78, blue: 0.30)
    static let good = Color(red: 0.25, green: 0.85, blue: 0.55)

    static var gradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var heroGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.36, green: 0.25, blue: 0.95), Color(red: 0.10, green: 0.55, blue: 0.95), Color(red: 0.05, green: 0.80, blue: 0.80)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct SectionTitle: View {
    let title: String
    var subtitle: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.sub)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PriceTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundColor(.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(text == "مجاني" ? Theme.good : Theme.gold)
            .clipShape(Capsule())
    }
}

struct ToolTile: View {
    let icon: String
    let title: String
    var price: String = ""
    var highlighted: Bool = false
    var compact: Bool = false

    var body: some View {
        VStack(spacing: compact ? 6 : 10) {
            ZStack {
                RoundedRectangle(cornerRadius: compact ? 12 : 14, style: .continuous)
                    .fill(highlighted ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.card2))
                    .frame(width: compact ? 44 : 52, height: compact ? 44 : 52)
                Image(systemName: icon)
                    .font(.system(size: compact ? 19 : 22, weight: .medium))
                    .foregroundColor(.white)
            }
            Text(title)
                .font(.system(size: compact ? 11 : 13, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !price.isEmpty {
                PriceTag(text: price)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, compact ? 8 : 14)
        .padding(.horizontal, 4)
        .background(compact ? Color.clear : Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(compact ? Color.clear : Theme.line, lineWidth: 1)
        )
        .contentShape(Rectangle())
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
                Text(title).font(.system(size: 16, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.gradient)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool

    var body: some View {
        Text(title)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(selected ? .white : Theme.sub)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(selected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.card2))
            .clipShape(Capsule())
    }
}

func money(_ value: Double) -> String {
    if value == 0 { return "$0" }
    if value < 0.01 { return String(format: "$%.4f", value) }
    return String(format: "$%.2f", value)
}
