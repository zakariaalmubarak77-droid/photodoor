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

    static func adjusted(_ img: UIImage, brightness: Double, contrast: Double, saturation: Double, warmth: Double) -> UIImage {
        let n = normalized(img)
        guard let cg = n.cgImage else { return n }
        var ci = CIImage(cgImage: cg)
        if let f = CIFilter(name: "CIColorControls") {
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(brightness, forKey: kCIInputBrightnessKey)
            f.setValue(contrast, forKey: kCIInputContrastKey)
            f.setValue(saturation, forKey: kCIInputSaturationKey)
            if let o = f.outputImage { ci = o }
        }
        if abs(warmth) > 0.001, let f = CIFilter(name: "CITemperatureAndTint") {
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            f.setValue(CIVector(x: CGFloat(6500 - warmth * 2500), y: 0), forKey: "inputTargetNeutral")
            if let o = f.outputImage { ci = o }
        }
        return render(ci, fallback: n)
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
