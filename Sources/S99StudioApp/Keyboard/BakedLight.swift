import SwiftUI
import AppKit
import S99Core

/// Glows and shadows drawn once into small bitmaps. Live blurs of this size keep the graphics chip busy on
/// every frame, and the app then has to wait for it in the middle of a click.
enum BakedLight {
    /// Pixels per artwork point; soft light needs no more.
    private static let density: CGFloat = 0.5

    struct Halo { let image: CGImage; let margin: CGFloat }

    private struct Key: Hashable { let width: Int, height: Int }
    private static var halos: [Key: Halo] = [:]

    /// Light around a chosen keycap of the given size, with the shadow it casts underneath.
    @MainActor
    static func halo(for size: CGSize) -> Halo? {
        let key = Key(width: Int(size.width.rounded()), height: Int(size.height.rounded()))
        if let known = halos[key] { return known }
        let margin: CGFloat = 150
        let tint = CGColor(srgbRed: 0.66, green: 0.88, blue: 1, alpha: 1)
        let image = draw(CGSize(width: size.width + 2 * margin, height: size.height + 2 * margin)) { context in
            let cap = CGRect(x: margin, y: margin, width: size.width, height: size.height)
            softShape(cap.insetBy(dx: -16, dy: -16), radius: 20, color: tint.copy(alpha: 0.64)!, blur: 48, in: context)
            softShape(cap.insetBy(dx: -5, dy: -5), radius: 10, color: tint.copy(alpha: 0.95)!, blur: 18, in: context)
            softShape(cap.offsetBy(dx: 0, dy: 11), radius: 6, color: CGColor(gray: 0, alpha: 0.5), blur: 9, in: context)
        }
        let halo = image.map { Halo(image: $0, margin: margin) }
        halos[key] = halo
        return halo
    }

    /// Draws the light for every key size, a little at a time, so that no click has to wait for it.
    @MainActor
    static func prepare() async {
        for cap in S99ArtworkGeometry.keycaps {
            _ = halo(for: cap.base.size)
            await Task.yield()
        }
    }

    static let caseMargin: CGFloat = 130

    /// What the keyboard casts on the background.
    static let caseShadow: CGImage? = draw(CGSize(
        width: S99ArtworkGeometry.size.width + 2 * caseMargin, height: S99ArtworkGeometry.size.height + 2 * caseMargin
    )) { context in
        let body = S99ArtworkGeometry.caseRect.offsetBy(dx: caseMargin, dy: caseMargin)
        softShape(body.offsetBy(dx: 0, dy: 40), radius: 30, color: CGColor(gray: 0, alpha: 0.46), blur: 34, in: context)
        softShape(body.offsetBy(dx: 0, dy: 6), radius: 26, color: CGColor(gray: 0, alpha: 0.30), blur: 7, in: context)
    }

    private static func draw(_ size: CGSize, _ body: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: Int((size.width * density).rounded(.up)), height: Int((size.height * density).rounded(.up)),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        // Artwork coordinates run downwards.
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: density, y: -density)
        body(context)
        return context.makeImage()
    }

    /// Only the blurred copy lands in the picture; the shape itself is drawn far outside it.
    private static func softShape(_ rect: CGRect, radius: CGFloat, color: CGColor, blur: CGFloat, in context: CGContext) {
        let away: CGFloat = 10_000
        context.saveGState()
        // Shadow offsets ignore the context's transform, hence the density.
        context.setShadow(offset: CGSize(width: away * density, height: 0), blur: blur * 2 * density, color: color)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.addPath(CGPath(roundedRect: rect.offsetBy(dx: -away, dy: 0), cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
        context.restoreGState()
    }
}
