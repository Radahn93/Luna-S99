import SwiftUI
import AppKit
import ImageIO
import S99Core

/// The bundled keyboard picture and helpers for cutting single keycaps out of it.
enum KeyboardArtwork {
    /// The whole picture, decoded once. Drawing from the PNG would decode and rescale all of it again for
    /// every view that shows even a single key.
    static let image: CGImage? = {
        let url = Bundle.main.url(forResource: "S99Keyboard", withExtension: "png")
            ?? Bundle.module.url(forResource: "S99Keyboard", withExtension: "png")
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let png = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(
                  data: nil, width: png.width, height: png.height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else { return nil }
        context.draw(png, in: CGRect(x: 0, y: 0, width: png.width, height: png.height))
        return context.makeImage()
    }()

    /// One keycap and the part of the artwork it covers, in artwork points.
    struct Cut { let image: CGImage; let frame: CGRect }

    static let keycaps: [Int: Cut] = {
        guard let image else { return [:] }
        let density = CGFloat(image.width) / S99ArtworkGeometry.size.width
        return Dictionary(uniqueKeysWithValues: S99ArtworkGeometry.keycaps.compactMap { cap in
            let pixels = cap.base.scaled(density).integral
            return image.cropping(to: pixels).map { (cap.index, Cut(image: $0, frame: pixels.scaled(1 / density))) }
        })
    }()

    /// Does the slow part before the first window needs it.
    static func prepare() { DispatchQueue.global(qos: .userInitiated).async { _ = keycaps } }

    static func faceShape(_ cap: S99KeycapGeometry, scale: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: cap.faceTopRadius * scale,
            bottomLeadingRadius: cap.faceBottomRadius * scale,
            bottomTrailingRadius: cap.faceBottomRadius * scale,
            topTrailingRadius: cap.faceTopRadius * scale,
            style: .continuous
        )
    }

    static func capShape(scale: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: 5.5 * scale, style: .continuous)
    }
}

/// One keycap cut out of the artwork, `scale` points per artwork point.
struct KeycapImage: View {
    let cap: S99KeycapGeometry
    let scale: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let cut = KeyboardArtwork.keycaps[cap.index] {
                Image(decorative: cut.image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: cut.frame.width * scale, height: cut.frame.height * scale)
                    .offset(x: (cut.frame.minX - cap.base.minX) * scale, y: (cut.frame.minY - cap.base.minY) * scale)
            } else {
                Color(red: 0.2, green: 0.24, blue: 0.4)
            }
        }
        .frame(width: cap.base.width * scale, height: cap.base.height * scale, alignment: .topLeading)
        .clipShape(KeyboardArtwork.capShape(scale: scale))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
