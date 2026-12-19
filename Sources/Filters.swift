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
        f.setValue(ci, forKey: kCIInputImageKey)
        guard let o = f.outputImage else { return n }
        return render(o.cropped(to: ci.extent), fallback: n)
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
