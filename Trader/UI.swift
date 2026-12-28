import SwiftUI
import UIKit

// Colours for light + dark. One green accent; green/red for up/down.
enum Pal {
    static func ui(_ hex: UInt) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    static func dyn(_ light: UInt, _ dark: UInt) -> Color {
        Color(UIColor { tc in tc.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }
    static let bg     = dyn(0xFFFFFF, 0x0E1726)
    static let tile   = dyn(0xF4F4F6, 0x172234)
    static let tile2  = dyn(0xECEDF2, 0x1E2B3E)
    static let card   = dyn(0xFFFFFF, 0x152033)
    static let text   = dyn(0x111318, 0xF5F7FA)
    static let sub    = dyn(0x8A8F98, 0x9AA6B6)
    static let line   = dyn(0xE6E7EB, 0x263448)
    static let accent = dyn(0x0FA866, 0x16C784)
    static let up     = dyn(0x15A463, 0x16C784)
    static let down   = dyn(0xE23D3D, 0xEF5350)
}

func toneColor(_ t: Int) -> Color {
    switch t {
    case 2, 1:  return Pal.up
    case -1, -2: return Pal.down
    default:     return Pal.sub
    }
}

// Price with a sensible number of decimals for its size.
func fmtPrice(_ v: Double) -> String {
    let d: Int
    switch abs(v) {
    case 1000...:  d = 2
    case 100...:   d = 2
    case 10...:    d = 3
    case 1...:     d = 4
    default:       d = 5
    }
    return String(format: "%.\(d)f", v)
}

func fmtSigned(_ v: Double, _ dec: Int = 2) -> String {
    (v >= 0 ? "+" : "") + String(format: "%.\(dec)f", v)
}

// A rounded tile used across the app.
struct Card<Content: View>: View {
    var pad: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(pad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Pal.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Pal.line, lineWidth: 1))
    }
}

struct Pill: View {
    let text: String
    var on: Bool = false
    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(on ? .white : Pal.text)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(on ? Pal.accent : Pal.tile)
            .clipShape(Capsule())
    }
}
