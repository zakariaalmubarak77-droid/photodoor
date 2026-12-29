import UIKit
import SwiftUI

/// Preview pictures drawn by the app itself (no bundled or third-party images).
enum Art {
    enum Back {
        case park, beach, night, mountains, checker
        case plain(UInt32)
    }

    struct Person {
        var shirt: UInt32 = 0xB128C7
        var makeup = false
        var scale: CGFloat = 1
        var lift: CGFloat = 0
    }

    private static var store: [String: UIImage] = [:]
    private static let lock = NSLock()

    static func cached(_ key: String, _ make: () -> UIImage) -> UIImage {
        lock.lock()
        let hit = store[key]
        lock.unlock()
        if let hit = hit { return hit }
        let img = make()
        lock.lock()
        store[key] = img
        lock.unlock()
        return img
    }

    static func canvas(_ size: CGSize, _ body: (CGContext) -> Void) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { r in body(r.cgContext) }
    }

    // MARK: drawing

    private static func gradient(_ c: CGContext, _ size: CGSize, _ colors: [UInt32]) {
        let list = colors.map { UIColor(hex: $0).cgColor } as CFArray
        guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: list, locations: nil) else { return }
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
    }

    private static func fill(_ c: CGContext, _ hex: UInt32, alpha: CGFloat = 1) {
        c.setFillColor(UIColor(hex: hex).withAlphaComponent(alpha).cgColor)
    }

    private static func drawBack(_ c: CGContext, _ s: CGSize, _ back: Back) {
        let w = s.width, h = s.height, u = min(w, h)
        switch back {
        case .park:
            gradient(c, s, [0x8FD2F5, 0xE6F7FF])
            fill(c, 0xFFE9A8)
            c.fillEllipse(in: CGRect(x: w * 0.10, y: h * 0.10, width: u * 0.2, height: u * 0.2))
            fill(c, 0x8FD08A)
            c.fillEllipse(in: CGRect(x: -w * 0.35, y: h * 0.60, width: w * 1.05, height: h * 0.9))
            fill(c, 0x69B870)
            c.fillEllipse(in: CGRect(x: w * 0.30, y: h * 0.68, width: w * 1.1, height: h * 0.9))
        case .beach:
            gradient(c, s, [0xFFC27A, 0xFF7C8F])
            fill(c, 0xFFF1C2)
            c.fillEllipse(in: CGRect(x: w * 0.12, y: h * 0.30, width: u * 0.28, height: u * 0.28))
            fill(c, 0x3F6FD1)
            c.fill(CGRect(x: 0, y: h * 0.56, width: w, height: h * 0.2))
            fill(c, 0xF3D9A4)
            c.fill(CGRect(x: 0, y: h * 0.74, width: w, height: h * 0.26))
        case .night:
            gradient(c, s, [0x0E1030, 0x30287A])
            fill(c, 0xFFFFFF, alpha: 0.9)
            let stars: [(CGFloat, CGFloat)] = [(0.08, 0.12), (0.2, 0.3), (0.33, 0.08), (0.45, 0.22), (0.6, 0.1), (0.7, 0.33), (0.9, 0.28), (0.15, 0.45), (0.52, 0.4), (0.95, 0.08)]
            for (x, y) in stars {
                c.fillEllipse(in: CGRect(x: w * x, y: h * y, width: u * 0.012, height: u * 0.012))
            }
            fill(c, 0xF4F1D0)
            c.fillEllipse(in: CGRect(x: w * 0.12, y: h * 0.10, width: u * 0.15, height: u * 0.15))
            let towers: [(CGFloat, CGFloat, CGFloat)] = [(0.0, 0.16, 0.42), (0.17, 0.12, 0.30), (0.30, 0.15, 0.50), (0.56, 0.14, 0.36), (0.71, 0.13, 0.52), (0.85, 0.15, 0.34)]
            for (i, t) in towers.enumerated() {
                fill(c, 0x080919)
                let r = CGRect(x: w * t.0, y: h * (1 - t.2), width: w * t.1, height: h * t.2)
                c.fill(r)
                fill(c, 0xFFD76A)
                let cols = 3, rows = Int(t.2 * 12)
                for a in 0..<cols {
                    for b in 0..<rows where (a + b + i) % 3 != 0 {
                        c.fill(CGRect(x: r.minX + r.width * (0.16 + 0.27 * CGFloat(a)), y: r.minY + h * 0.03 + h * 0.07 * CGFloat(b), width: r.width * 0.14, height: h * 0.03))
                    }
                }
            }
        case .mountains:
            gradient(c, s, [0xFA9E59, 0x734DBF, 0x141F4D])
            fill(c, 0xFFEDB3)
            c.fillEllipse(in: CGRect(x: w * 0.16, y: h * 0.16, width: u * 0.2, height: u * 0.2))
            fill(c, 0x0F1430)
            let pts: [(CGFloat, CGFloat)] = [(0, 1), (0, 0.70), (0.275, 0.50), (0.5, 0.68), (0.708, 0.54), (1, 0.75), (1, 1)]
            c.beginPath()
            c.move(to: CGPoint(x: w * pts[0].0, y: h * pts[0].1))
            for p in pts.dropFirst() { c.addLine(to: CGPoint(x: w * p.0, y: h * p.1)) }
            c.closePath()
            c.fillPath()
        case .checker:
            fill(c, 0xFFFFFF)
            c.fill(CGRect(origin: .zero, size: s))
            fill(c, 0xE2E2E8)
            let q = u / 9
            var y: CGFloat = 0
            var row = 0
            while y < h {
                var x: CGFloat = row % 2 == 0 ? 0 : q
                while x < w {
                    c.fill(CGRect(x: x, y: y, width: q, height: q))
                    x += q * 2
                }
                y += q
                row += 1
            }
        case .plain(let hex):
            fill(c, hex)
            c.fill(CGRect(origin: .zero, size: s))
        }
    }

    private static func drawPerson(_ c: CGContext, _ s: CGSize, _ p: Person) {
        let w = s.width, h = s.height
        let r = min(w, h) * 0.17 * p.scale
        let cx = w / 2
        let cy = h * (0.42 + p.lift)
        // hair behind
        fill(c, 0x2B1B17)
        c.fillEllipse(in: CGRect(x: cx - 1.14 * r, y: cy - 1.25 * r, width: 2.28 * r, height: 2.5 * r))
        // body
        fill(c, p.shirt)
        let top = cy + 1.5 * r
        UIBezierPath(roundedRect: CGRect(x: cx - 2.1 * r, y: top, width: 4.2 * r, height: max(h - top, 0) + 3 * r), cornerRadius: 1.2 * r).fill()
        // neck
        fill(c, 0xE3B48D)
        UIBezierPath(roundedRect: CGRect(x: cx - 0.36 * r, y: cy + 0.6 * r, width: 0.72 * r, height: 1.25 * r), cornerRadius: 0.34 * r).fill()
        // face
        fill(c, 0xF2C9A5)
        c.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
        // fringe
        fill(c, 0x2B1B17)
        let fringe = UIBezierPath()
        fringe.addArc(withCenter: CGPoint(x: cx, y: cy), radius: r * 1.03, startAngle: .pi, endAngle: 2 * .pi, clockwise: true)
        fringe.addQuadCurve(to: CGPoint(x: cx - r * 1.03, y: cy), controlPoint: CGPoint(x: cx, y: cy - r * 0.62))
        fringe.fill()
        if p.makeup {
            fill(c, 0xB128C7, alpha: 0.55)
            for side in [-1.0, 1.0] {
                c.fillEllipse(in: CGRect(x: cx + CGFloat(side) * 0.36 * r - 0.2 * r, y: cy + 0.0 * r, width: 0.4 * r, height: 0.2 * r))
            }
            fill(c, 0xFF6F91, alpha: 0.38)
            for side in [-1.0, 1.0] {
                c.fillEllipse(in: CGRect(x: cx + CGFloat(side) * 0.58 * r - 0.2 * r, y: cy + 0.26 * r, width: 0.4 * r, height: 0.34 * r))
            }
        }
        // eyes
        fill(c, 0x2A1A16)
        let e = p.makeup ? 0.105 * r : 0.085 * r
        for side in [-1.0, 1.0] {
            c.fillEllipse(in: CGRect(x: cx + CGFloat(side) * 0.36 * r - e, y: cy + 0.14 * r - e, width: 2 * e, height: 2 * e))
        }
        // mouth
        if p.makeup {
            fill(c, 0xD81E4A)
            c.fillEllipse(in: CGRect(x: cx - 0.27 * r, y: cy + 0.44 * r, width: 0.54 * r, height: 0.22 * r))
        } else {
            c.setStrokeColor(UIColor(hex: 0x9A5B45).cgColor)
            c.setLineWidth(0.07 * r)
            c.setLineCap(.round)
            c.beginPath()
            c.addArc(center: CGPoint(x: cx, y: cy + 0.34 * r), radius: 0.28 * r, startAngle: 0.2 * .pi, endAngle: 0.8 * .pi, clockwise: false)
            c.strokePath()
        }
    }

    static func scene(_ size: CGSize, _ back: Back, _ person: Person?) -> UIImage {
        canvas(size) { c in
            drawBack(c, size, back)
            if let p = person { drawPerson(c, size, p) }
        }
    }

    /// Right half shows `before`, left half shows `after` (Arabic reading order).
    static func split(_ before: UIImage, _ after: UIImage) -> UIImage {
        let s = after.size
        return canvas(s) { c in
            after.draw(in: CGRect(origin: .zero, size: s))
            c.saveGState()
            c.clip(to: CGRect(x: s.width / 2, y: 0, width: s.width / 2, height: s.height))
            before.draw(in: CGRect(origin: .zero, size: s))
            c.restoreGState()
            c.setFillColor(UIColor.white.cgColor)
            c.fill(CGRect(x: s.width / 2 - 2, y: 0, width: 4, height: s.height))
            let d = s.height * 0.16
            let mx = s.width / 2, my = s.height / 2
            c.saveGState()
            c.setShadow(offset: .zero, blur: 10, color: UIColor.black.withAlphaComponent(0.3).cgColor)
            c.fillEllipse(in: CGRect(x: mx - d / 2, y: my - d / 2, width: d, height: d))
            c.restoreGState()
            fill(c, 0xB128C7)
            for side in [-1.0, 1.0] {
                let k = CGFloat(side)
                c.beginPath()
                c.move(to: CGPoint(x: mx + k * d * 0.32, y: my))
                c.addLine(to: CGPoint(x: mx + k * d * 0.12, y: my - d * 0.17))
                c.addLine(to: CGPoint(x: mx + k * d * 0.12, y: my + d * 0.17))
                c.closePath()
                c.fillPath()
            }
        }
    }

    private static func pixelated(_ img: UIImage, _ factor: CGFloat) -> UIImage {
        let s = img.size
        let small = canvas(CGSize(width: max(1, (s.width / factor).rounded()), height: max(1, (s.height / factor).rounded()))) { c in
            c.interpolationQuality = .low
            img.draw(in: CGRect(x: 0, y: 0, width: (s.width / factor).rounded(), height: (s.height / factor).rounded()))
        }
        return canvas(s) { c in
            c.interpolationQuality = .none
            small.draw(in: CGRect(origin: .zero, size: s))
        }
    }

    private static func rounded(_ img: UIImage, in rect: CGRect, radius: CGFloat, _ c: CGContext) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        c.saveGState()
        path.addClip()
        img.draw(in: rect)
        c.restoreGState()
        UIColor.white.setStroke()
        path.lineWidth = 5
        path.stroke()
    }

    // MARK: ready pictures

    private static let wide = CGSize(width: 560, height: 380)
    private static let square = CGSize(width: 360, height: 360)

    /// Before/after picture for an AI tool id (or "generate").
    static func tool(_ id: String) -> UIImage {
        cached("tool-" + id) {
            let s = wide
            let base = scene(s, .park, Person())
            switch id {
            case "removebg":
                return split(base, scene(s, .checker, Person()))
            case "enhance":
                var a = FX.Adjust()
                a.blur = 0.9
                a.saturation = 0.5
                a.contrast = 0.78
                return split(FX.adjusted(base, a), base)
            case "upscale":
                return split(pixelated(base, 14), base)
            case "edit":
                return split(base, scene(s, .night, Person(shirt: 0xFFC53D)))
            case "bg":
                return split(scene(s, .plain(0xD9D9DF), Person()), scene(s, .beach, Person()))
            case "makeup":
                let tone: Back = .plain(0xF7E6EA)
                return split(scene(s, tone, Person(scale: 2.0, lift: 0.04)), scene(s, tone, Person(makeup: true, scale: 2.0, lift: 0.04)))
            case "merge":
                let a = scene(square, .plain(0xD9D9DF), Person())
                let b = scene(square, .beach, nil)
                let before = canvas(s) { c in
                    fill(c, 0xF4F4F6)
                    c.fill(CGRect(origin: .zero, size: s))
                    rounded(b, in: CGRect(x: 385, y: 175, width: 150, height: 150), radius: 22, c)
                    rounded(a, in: CGRect(x: 305, y: 55, width: 150, height: 150), radius: 22, c)
                }
                return split(before, scene(s, .beach, Person()))
            case "generate":
                let before = canvas(s) { c in
                    fill(c, 0xF4F4F6)
                    c.fill(CGRect(origin: .zero, size: s))
                    fill(c, 0xFFFFFF)
                    UIBezierPath(roundedRect: CGRect(x: 305, y: 95, width: 230, height: 190), cornerRadius: 24).fill()
                    fill(c, 0xD9D9E0)
                    for (i, len) in [180, 150, 110].enumerated() {
                        UIBezierPath(roundedRect: CGRect(x: 515 - len, y: 125 + i * 34, width: len, height: 14), cornerRadius: 7).fill()
                    }
                    fill(c, 0xB128C7)
                    UIBezierPath(roundedRect: CGRect(x: 425, y: 232, width: 90, height: 30), cornerRadius: 15).fill()
                }
                return split(before, scene(s, .mountains, nil))
            case "cartoon":
                var a = FX.Adjust()
                a.saturation = 1.9
                a.contrast = 1.4
                return split(base, FX.adjusted(base, a))
            case "colorize":
                var a = FX.Adjust()
                a.saturation = 0
                return split(FX.adjusted(base, a), base)
            case "beautify":
                let tone: Back = .plain(0xF7E6EA)
                return split(scene(s, tone, Person(scale: 2.0, lift: 0.04)), scene(s, tone, Person(makeup: true, scale: 2.0, lift: 0.04)))
            case "erase":
                return split(base, scene(s, .park, nil))
            default:
                return base
            }
        }
    }

    /// The picture all free-tool previews start from.
    static var base: UIImage { cached("base") { scene(CGSize(width: 480, height: 360), .park, Person()) } }
    static var baseSquare: UIImage { cached("base-sq") { scene(square, .park, Person()) } }

    static func onColor(_ i: Int) -> UIImage {
        cached("color-\(i)") {
            var hex: UInt32 = 0xFFFFFF
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            if Palette.colors[i].getRed(&r, green: &g, blue: &b, alpha: &a) {
                hex = (UInt32(r * 255) << 16) | (UInt32(g * 255) << 8) | UInt32(b * 255)
            }
            return scene(square, .plain(hex), Person(shirt: i == 1 ? 0xF4F4F6 : 0x24242C))
        }
    }

    static var cutout: UIImage { cached("cutout") { scene(square, .checker, Person()) } }

    static var blurredBack: UIImage {
        cached("blurback") {
            var a = FX.Adjust()
            a.blur = 1.6
            let back = FX.adjusted(scene(square, .park, nil), a)
            return canvas(square) { c in
                back.draw(in: CGRect(origin: .zero, size: square))
                drawPerson(c, square, Person())
            }
        }
    }

    static func filter(_ id: String) -> UIImage {
        cached("filter-" + id) { FX.filtered(baseSquare, preset: id) }
    }

    static func swatch(_ b: Backdrop) -> UIImage {
        cached("swatch-" + b.id) { b.render(square) }
    }

    static func onBackdrop(_ b: Backdrop) -> UIImage {
        cached("onback-" + b.id) {
            let back = b.render(square)
            let dark = ["s1", "s11", "g4", "p6"].contains(b.id)
            return canvas(square) { c in
                back.draw(in: CGRect(origin: .zero, size: square))
                drawPerson(c, square, Person(shirt: dark ? 0xF4F4F6 : 0x24242C))
            }
        }
    }

    /// Four backgrounds in one tile, for the "N more inside" cards.
    static func mosaic(_ group: Int) -> UIImage {
        cached("mosaic-\(group)") {
            let list = Backdrop.list(group)
            let picks = group == 0 ? [4, 10, 6, 13] : [0, 1, 2, 3]
            let half = CGSize(width: square.width / 2, height: square.height / 2)
            return canvas(square) { _ in
                for (i, p) in picks.enumerated() where p < list.count {
                    list[p].render(square).draw(in: CGRect(x: CGFloat(i % 2) * half.width, y: CGFloat(i / 2) * half.height, width: half.width, height: half.height))
                }
            }
        }
    }

    static var collage: UIImage {
        cached("collage") { FX.collage((0..<4).map { sample($0) }, layout: 0, ratio: 1, gap: 0.02, color: .white, long: 360) }
    }

    /// Stand-in photos (screenshots on the simulator only).
    static func sample(_ i: Int) -> UIImage {
        let k = ((i % 12) + 12) % 12
        return cached("sample-\(k)") {
            let backs: [Back] = [.park, .beach, .mountains, .night, .plain(0xF7E6EA), .plain(0xDDE9F7)]
            let shirts: [UInt32] = [0xB128C7, 0x2F6BFF, 0xFFB020, 0x16A37B]
            let person: Person? = k % 3 == 2 ? nil : Person(shirt: shirts[k % shirts.count])
            return scene(square, backs[k % backs.count], person)
        }
    }
}
