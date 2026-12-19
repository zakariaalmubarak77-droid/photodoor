import UIKit
import CoreImage
import Vision

// On-device image tools (free, no internet).
enum FX {
    static let ctx = CIContext(options: nil)

    struct Preset: Identifiable, Hashable {
        let id: String
        let title: String
    }

    static let presets: [Preset] = [
        Preset(id: "CIPhotoEffectChrome", title: "حيوي"),
        Preset(id: "CIPhotoEffectInstant", title: "دافئ"),
        Preset(id: "CIPhotoEffectFade", title: "باهت"),
        Preset(id: "CIPhotoEffectProcess", title: "بارد"),
        Preset(id: "CIPhotoEffectTransfer", title: "قديم"),
        Preset(id: "CISepiaTone", title: "بنّي"),
        Preset(id: "CIPhotoEffectMono", title: "أبيض وأسود"),
        Preset(id: "CIPhotoEffectNoir", title: "نوار"),
        Preset(id: "CIPhotoEffectTonal", title: "رمادي")
    ]

    /// Stronger looks. Sizes follow the photo size (see `effectParams`).
    static let effects: [Preset] = [
        Preset(id: "CIComicEffect", title: "كوميك"),
        Preset(id: "CIBloom", title: "توهّج"),
        Preset(id: "CIGloom", title: "حالم"),
        Preset(id: "CIPixellate", title: "بكسل"),
        Preset(id: "CICrystallize", title: "كريستال"),
        Preset(id: "CIPointillize", title: "تنقيط"),
        Preset(id: "CIColorPosterize", title: "بوستر"),
        Preset(id: "CIColorInvert", title: "نيجاتيف"),
        Preset(id: "CIThermal", title: "حراري"),
        Preset(id: "CIXRay", title: "أشعة")
    ]

    /// Filter key -> fraction of the photo's longest side.
    private static let effectParams: [String: [String: Double]] = [
        "CIPixellate": ["inputScale": 0.022],
        "CICrystallize": ["inputRadius": 0.022],
        "CIPointillize": ["inputRadius": 0.012],
        "CIBloom": ["inputRadius": 0.02],
        "CIGloom": ["inputRadius": 0.025]
    ]

    static func hasAlpha(_ img: UIImage) -> Bool {
        guard let a = img.cgImage?.alphaInfo else { return false }
        return !(a == .none || a == .noneSkipFirst || a == .noneSkipLast)
    }

    /// Redraws the image upright at scale 1 so pixel size == point size.
    static func normalized(_ img: UIImage) -> UIImage {
        if img.imageOrientation == .up && img.scale == 1 { return img }
        let size = CGSize(width: img.size.width * img.scale, height: img.size.height * img.scale)
        return draw(size: size, opaque: !hasAlpha(img)) { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func resized(_ img: UIImage, maxSide: CGFloat) -> UIImage {
        let n = normalized(img)
        let longest = max(n.size.width, n.size.height)
        if longest <= maxSide { return n }
        let k = maxSide / longest
        let size = CGSize(width: (n.size.width * k).rounded(), height: (n.size.height * k).rounded())
        return draw(size: size, opaque: !hasAlpha(n)) { _ in
            n.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func rotated(_ img: UIImage) -> UIImage {
        let n = normalized(img)
        let size = CGSize(width: n.size.height, height: n.size.width)
        return draw(size: size, opaque: !hasAlpha(n)) { c in
            c.translateBy(x: size.width / 2, y: size.height / 2)
            c.rotate(by: .pi / 2)
            n.draw(in: CGRect(x: -n.size.width / 2, y: -n.size.height / 2, width: n.size.width, height: n.size.height))
        }
    }

    static func mirrored(_ img: UIImage) -> UIImage {
        let n = normalized(img)
        return draw(size: n.size, opaque: !hasAlpha(n)) { c in
            c.translateBy(x: n.size.width, y: 0)
            c.scaleBy(x: -1, y: 1)
            n.draw(in: CGRect(origin: .zero, size: n.size))
        }
    }

    /// Center crop to width/height ratio.
    static func cropped(_ img: UIImage, ratio: CGFloat) -> UIImage {
        let n = normalized(img)
        guard let cg = n.cgImage, ratio > 0 else { return n }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        var cw = w, ch = w / ratio
        if ch > h { ch = h; cw = h * ratio }
        let rect = CGRect(x: ((w - cw) / 2).rounded(), y: ((h - ch) / 2).rounded(), width: cw.rounded(), height: ch.rounded())
        guard let out = cg.cropping(to: rect) else { return n }
        return UIImage(cgImage: out)
    }

    struct Adjust: Equatable {
        var brightness = 0.0
        var contrast = 1.0
        var saturation = 1.0
        var warmth = 0.0
        var sharpness = 0.0
        var vignette = 0.0
        var blur = 0.0

        var isNeutral: Bool { self == Adjust() }
    }

    static func adjusted(_ img: UIImage, _ a: Adjust) -> UIImage {
        let n = normalized(img)
        guard let cg = n.cgImage else { return n }
        let base = CIImage(cgImage: cg)
        var ci = base
        let scale = Double(max(cg.width, cg.height)) / 1000.0
        if let f = CIFilter(name: "CIColorControls") {
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(a.brightness, forKey: kCIInputBrightnessKey)
            f.setValue(a.contrast, forKey: kCIInputContrastKey)
            f.setValue(a.saturation, forKey: kCIInputSaturationKey)
            if let o = f.outputImage { ci = o }
        }
        if abs(a.warmth) > 0.001, let f = CIFilter(name: "CITemperatureAndTint") {
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            f.setValue(CIVector(x: CGFloat(6500 - a.warmth * 2500), y: 0), forKey: "inputTargetNeutral")
            if let o = f.outputImage { ci = o }
        }
        if a.sharpness > 0.001, let f = CIFilter(name: "CISharpenLuminance") {
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(a.sharpness * 1.5, forKey: kCIInputSharpnessKey)
            if let o = f.outputImage { ci = o }
        }
        if a.blur > 0.001, let f = CIFilter(name: "CIGaussianBlur") {
            f.setValue(ci.clampedToExtent(), forKey: kCIInputImageKey)
            f.setValue(a.blur * 12 * scale, forKey: kCIInputRadiusKey)
            if let o = f.outputImage { ci = o.cropped(to: base.extent) }
        }
        if a.vignette > 0.001, let f = CIFilter(name: "CIVignette") {
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(a.vignette * 2.0, forKey: kCIInputIntensityKey)
            f.setValue(2.0, forKey: kCIInputRadiusKey)
            if let o = f.outputImage { ci = o }
        }
        return render(ci.cropped(to: base.extent), fallback: n)
    }

    /// Keeps the subject sharp and blurs everything behind it.
    static func blurredBackground(_ img: UIImage) throws -> UIImage {
        let n = resized(img, maxSide: 4096)
        let cut = try cutout(n)
        var a = Adjust()
        a.blur = 1.0
        let back = adjusted(n, a)
        return draw(size: n.size, opaque: true) { _ in
            back.draw(in: CGRect(origin: .zero, size: n.size))
            cut.draw(in: CGRect(origin: .zero, size: n.size))
        }
    }

    static func bordered(_ img: UIImage, color: UIColor, fraction: CGFloat) -> UIImage {
        let n = normalized(img)
        let pad = (max(n.size.width, n.size.height) * fraction).rounded()
        let size = CGSize(width: n.size.width + pad * 2, height: n.size.height + pad * 2)
        return draw(size: size, opaque: true) { c in
            color.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            n.draw(in: CGRect(x: pad, y: pad, width: n.size.width, height: n.size.height))
        }
    }

    /// Fits the whole photo into a ratio canvas over a blurred copy of itself.
    static func fitted(_ img: UIImage, ratio: CGFloat) -> UIImage {
        let n = normalized(img)
        let w = n.size.width, h = n.size.height
        var cw = w, ch = w / ratio
        if ch < h { ch = h; cw = h * ratio }
        let size = CGSize(width: cw.rounded(), height: ch.rounded())
        var a = Adjust()
        a.blur = 1.5
        a.brightness = -0.08
        let back = adjusted(resized(n, maxSide: 900), a)
        return draw(size: size, opaque: true) { _ in
            let k = max(size.width / back.size.width, size.height / back.size.height)
            let bw = back.size.width * k, bh = back.size.height * k
            back.draw(in: CGRect(x: (size.width - bw) / 2, y: (size.height - bh) / 2, width: bw, height: bh))
            n.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
    }

    /// center: 0...1 in image space. fontFraction: font size / image width.
    static func withText(_ img: UIImage, text: String, center: CGPoint, fontFraction: CGFloat, color: UIColor, bold: Bool, shadow: Bool) -> UIImage {
        let n = normalized(img)
        let fontSize = max(8, n.size.width * fontFraction)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        var attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: bold ? .heavy : .regular),
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        if shadow {
            let sh = NSShadow()
            sh.shadowColor = UIColor.black.withAlphaComponent(0.6)
            sh.shadowBlurRadius = fontSize * 0.12
            sh.shadowOffset = CGSize(width: 0, height: fontSize * 0.04)
            attrs[.shadow] = sh
        }
        let str = NSAttributedString(string: text, attributes: attrs)
        let box = str.boundingRect(with: CGSize(width: n.size.width * 0.96, height: n.size.height), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let rect = CGRect(x: center.x * n.size.width - box.width / 2, y: center.y * n.size.height - box.height / 2, width: box.width, height: box.height)
        return draw(size: n.size, opaque: !hasAlpha(n)) { _ in
            n.draw(in: CGRect(origin: .zero, size: n.size))
            str.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
    }

    struct Stroke {
        var points: [CGPoint]
        var color: UIColor
        var widthFraction: CGFloat
    }

    /// Stroke points are 0...1 in image space.
    static func withStrokes(_ img: UIImage, strokes: [Stroke]) -> UIImage {
        let n = normalized(img)
        return draw(size: n.size, opaque: !hasAlpha(n)) { c in
            n.draw(in: CGRect(origin: .zero, size: n.size))
            c.setLineCap(.round)
            c.setLineJoin(.round)
            for s in strokes where !s.points.isEmpty {
                c.setStrokeColor(s.color.cgColor)
                c.setLineWidth(max(1, s.widthFraction * n.size.width))
                let pts = s.points.map { CGPoint(x: $0.x * n.size.width, y: $0.y * n.size.height) }
                c.beginPath()
                c.move(to: pts[0])
                if pts.count == 1 { c.addLine(to: CGPoint(x: pts[0].x + 0.1, y: pts[0].y + 0.1)) }
                for p in pts.dropFirst() { c.addLine(to: p) }
                c.strokePath()
            }
        }
    }

    static func autoEnhanced(_ img: UIImage) -> UIImage {
        let n = normalized(img)
        guard let cg = n.cgImage else { return n }
        var ci = CIImage(cgImage: cg)
        for f in ci.autoAdjustmentFilters(options: [.redEye: false]) {
            f.setValue(ci, forKey: kCIInputImageKey)
            if let o = f.outputImage { ci = o }
        }
        return render(ci, fallback: n)
    }

    static func filtered(_ img: UIImage, preset: String) -> UIImage {
        let n = normalized(img)
        guard let cg = n.cgImage, let f = CIFilter(name: preset) else { return n }
        let ci = CIImage(cgImage: cg)
        if let params = effectParams[preset] {
            f.setValue(ci.clampedToExtent(), forKey: kCIInputImageKey)
            let side = Double(max(cg.width, cg.height))
            for (key, fraction) in params { f.setValue(max(1.0, side * fraction), forKey: key) }
            if f.inputKeys.contains(kCIInputCenterKey) {
                f.setValue(CIVector(x: ci.extent.midX, y: ci.extent.midY), forKey: kCIInputCenterKey)
            }
        } else {
            f.setValue(ci, forKey: kCIInputImageKey)
        }
        guard let o = f.outputImage else { return n }
        return render(o.cropped(to: ci.extent), fallback: n)
    }

    /// Places a transparent cutout on a ready-made background.
    static func onBackdrop(_ img: UIImage, _ backdrop: Backdrop) -> UIImage {
        let n = normalized(img)
        let back = backdrop.render(n.size)
        return draw(size: n.size, opaque: true) { _ in
            back.draw(in: CGRect(origin: .zero, size: n.size))
            n.draw(in: CGRect(origin: .zero, size: n.size))
        }
    }

    /// layout: 0 grid, 1 side by side, 2 stacked. ratio = width / height. gap is a fraction of the long side.
    static func collage(_ images: [UIImage], layout: Int, ratio: CGFloat, gap: CGFloat, color: UIColor, long: CGFloat = 2400) -> UIImage {
        let size = ratio >= 1 ? CGSize(width: long, height: (long / ratio).rounded()) : CGSize(width: (long * ratio).rounded(), height: long)
        let n = images.count
        var rows: [Int] = []
        if n > 0 {
            switch layout {
            case 1: rows = [n]
            case 2: rows = Array(repeating: 1, count: n)
            default:
                let root = Double(n).squareRoot()
                let rc = max(1, min(n, Int(ratio < 0.9 ? root.rounded(.up) : root.rounded())))
                let base = n / rc, extra = n % rc
                rows = (0..<rc).map { $0 < rc - extra ? base : base + 1 }
            }
        }
        let g = gap * long
        return draw(size: size, opaque: true) { c in
            color.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            var index = 0
            let rowH = (size.height - g * CGFloat(rows.count + 1)) / CGFloat(max(rows.count, 1))
            for (ri, k) in rows.enumerated() {
                let cellW = (size.width - g * CGFloat(k + 1)) / CGFloat(k)
                for ci in 0..<k where index < n {
                    let rect = CGRect(x: g + CGFloat(ci) * (cellW + g), y: g + CGFloat(ri) * (rowH + g), width: cellW, height: rowH)
                    let im = normalized(images[index])
                    index += 1
                    guard im.size.width > 0, im.size.height > 0 else { continue }
                    let s = max(rect.width / im.size.width, rect.height / im.size.height)
                    let w = im.size.width * s, h = im.size.height * s
                    c.saveGState()
                    c.clip(to: rect)
                    im.draw(in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
                    c.restoreGState()
                }
            }
        }
    }

    /// Places a transparent cutout on a solid colour.
    static func onColor(_ img: UIImage, color: UIColor) -> UIImage {
        let n = normalized(img)
        return draw(size: n.size, opaque: true) { c in
            color.setFill()
            c.fill(CGRect(origin: .zero, size: n.size))
            n.draw(in: CGRect(origin: .zero, size: n.size))
        }
    }

    /// Apple's on-device subject cutout (iOS 17+).
    static func cutout(_ img: UIImage) throws -> UIImage {
        guard #available(iOS 17.0, *) else {
            throw AIError("هذه الأداة تحتاج iOS 17 أو أحدث.")
        }
        let n = resized(img, maxSide: 4096)
        guard let cg = n.cgImage else { throw AIError("تعذّر قراءة الصورة.") }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try handler.perform([request])
        guard let obs = request.results?.first, !obs.allInstances.isEmpty else {
            throw AIError("لم أجد شيئاً واضحاً في الصورة لأفصله عن الخلفية.")
        }
        let buffer = try obs.generateMaskedImage(ofInstances: obs.allInstances, from: handler, croppedToInstancesExtent: false)
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let out = ctx.createCGImage(ci, from: ci.extent) else {
            throw AIError("تعذّر إنشاء الصورة.")
        }
        return UIImage(cgImage: out)
    }

    static func encoded(_ img: UIImage) -> (data: Data, ext: String)? {
        let n = normalized(img)
        if hasAlpha(n) {
            guard let d = n.pngData() else { return nil }
            return (d, "png")
        }
        guard let d = n.jpegData(compressionQuality: 0.95) else { return nil }
        return (d, "jpg")
    }

    // MARK: helpers

    private static func render(_ ci: CIImage, fallback: UIImage) -> UIImage {
        guard let out = ctx.createCGImage(ci, from: ci.extent) else { return fallback }
        return UIImage(cgImage: out)
    }

    private static func draw(size: CGSize, opaque: Bool, _ body: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        let safe = CGSize(width: max(1, size.width), height: max(1, size.height))
        return UIGraphicsImageRenderer(size: safe, format: format).image { r in
            body(r.cgContext)
        }
    }
}

// MARK: - Ready-made backgrounds (colours, gradients, patterns), all drawn in code

struct Backdrop: Identifiable {
    enum Kind {
        case solid(UInt32)
        case gradient(UInt32, UInt32)
        case dots(UInt32, UInt32)
        case stripes(UInt32, UInt32)
        case diagonal(UInt32, UInt32)
        case checks(UInt32, UInt32)
        case grid(UInt32, UInt32)
    }

    let id: String
    let title: String
    /// 0 colours, 1 gradients, 2 patterns.
    let group: Int
    let kind: Kind

    static let groupTitles = ["ألوان", "تدرّجات", "نقوش"]

    static let all: [Backdrop] = {
        let solids: [(String, UInt32)] = [("أبيض", 0xFFFFFF), ("أسود", 0x000000), ("رمادي فاتح", 0xE9E9EE), ("رمادي", 0x8A8A93), ("أحمر", 0xFF4040), ("برتقالي", 0xFF8A34), ("أصفر", 0xFFC733), ("أخضر", 0x40D973), ("نعناعي", 0xA8F0C6), ("سماوي", 0x7FD4F5), ("أزرق", 0x2699FF), ("كحلي", 0x1B2559), ("بنفسجي", 0x9E66FF), ("أرجواني", 0xB128C7), ("وردي", 0xFF73BF), ("زهري فاتح", 0xFFE1EC), ("بيج", 0xF1E3CF)]
        let gradients: [(String, UInt32, UInt32)] = [("غروب", 0xFFB36B, 0xFF5E8A), ("بحر", 0x4FC3F7, 0x2F54EB), ("نعناع", 0xA8F0C6, 0x2DB7A3), ("بنفسج", 0xE9C2FF, 0xB128C7), ("ليل", 0x2B2F77, 0x0B0B1E), ("خوخي", 0xFFE1C4, 0xFF9A8B), ("سماء", 0xE6F4FF, 0x8FC5FF), ("ذهبي", 0xFFF0B8, 0xF5A524)]
        var out: [Backdrop] = []
        for (i, c) in solids.enumerated() { out.append(Backdrop(id: "s\(i)", title: c.0, group: 0, kind: .solid(c.1))) }
        for (i, c) in gradients.enumerated() { out.append(Backdrop(id: "g\(i)", title: c.0, group: 1, kind: .gradient(c.1, c.2))) }
        out.append(Backdrop(id: "p0", title: "نقاط", group: 2, kind: .dots(0xF7F0FA, 0xB128C7)))
        out.append(Backdrop(id: "p1", title: "نقاط وردية", group: 2, kind: .dots(0xFFE9F3, 0xFF6FA5)))
        out.append(Backdrop(id: "p2", title: "خطوط", group: 2, kind: .stripes(0xFFFFFF, 0xDDE9F7)))
        out.append(Backdrop(id: "p3", title: "خطوط مائلة", group: 2, kind: .diagonal(0xFFF6D8, 0xFFC53D)))
        out.append(Backdrop(id: "p4", title: "مربعات", group: 2, kind: .checks(0xFFFFFF, 0xE9E9EE)))
        out.append(Backdrop(id: "p5", title: "شبكة", group: 2, kind: .grid(0xF7F7FA, 0xC9C9D6)))
        out.append(Backdrop(id: "p6", title: "مائل داكن", group: 2, kind: .diagonal(0x1B1B1F, 0x2E2E36)))
        out.append(Backdrop(id: "p7", title: "نقاط نعناع", group: 2, kind: .dots(0xE6FAF1, 0x2DB7A3)))
        return out
    }()

    static func find(_ id: String) -> Backdrop? { all.first { $0.id == id } }
    static func list(_ group: Int) -> [Backdrop] { all.filter { $0.group == group } }

    func render(_ size: CGSize) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let safe = CGSize(width: max(1, size.width), height: max(1, size.height))
        let w = safe.width, h = safe.height
        let u = max(w, h) / 22
        return UIGraphicsImageRenderer(size: safe, format: f).image { r in
            let c = r.cgContext
            func fill(_ hex: UInt32) { c.setFillColor(UIColor(hex: hex).cgColor) }
            func base(_ hex: UInt32) {
                fill(hex)
                c.fill(CGRect(origin: .zero, size: safe))
            }
            switch kind {
            case .solid(let a):
                base(a)
            case .gradient(let a, let b):
                let colors = [UIColor(hex: a).cgColor, UIColor(hex: b).cgColor] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
                    c.drawLinearGradient(g, start: .zero, end: CGPoint(x: w * 0.35, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
            case .dots(let a, let b):
                base(a)
                fill(b)
                var y = u / 2
                var row = 0
                while y < h + u {
                    var x = row % 2 == 0 ? u / 2 : u
                    while x < w + u {
                        c.fillEllipse(in: CGRect(x: x - u * 0.2, y: y - u * 0.2, width: u * 0.4, height: u * 0.4))
                        x += u
                    }
                    y += u * 0.87
                    row += 1
                }
            case .stripes(let a, let b):
                base(a)
                fill(b)
                var x: CGFloat = 0
                while x < w {
                    c.fill(CGRect(x: x, y: 0, width: u, height: h))
                    x += u * 2
                }
            case .diagonal(let a, let b):
                base(a)
                fill(b)
                c.saveGState()
                c.translateBy(x: w / 2, y: h / 2)
                c.rotate(by: .pi / 4)
                let d = (w + h)
                var x = -d
                while x < d {
                    c.fill(CGRect(x: x, y: -d, width: u * 0.8, height: d * 2))
                    x += u * 1.6
                }
                c.restoreGState()
            case .checks(let a, let b):
                base(a)
                fill(b)
                let q = u * 1.5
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
            case .grid(let a, let b):
                base(a)
                fill(b)
                let t = max(1, u * 0.07)
                var x = u
                while x < w {
                    c.fill(CGRect(x: x, y: 0, width: t, height: h))
                    x += u
                }
                var y = u
                while y < h {
                    c.fill(CGRect(x: 0, y: y, width: w, height: t))
                    y += u
                }
            }
        }
    }
}
