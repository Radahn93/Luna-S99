import SwiftUI
import S99Core

/// One effect to choose: a small keyboard showing it, and its name. It stands still until the pointer rests on it.
struct EffectCard<Preview: View>: View {
    let title: String
    let isChosen: Bool
    /// Less air around the keyboard, for a low window.
    var isTight = false
    let action: () -> Void
    /// Gets whether to move.
    @ViewBuilder let preview: (Bool) -> Preview
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        Button(action: action) {
            VStack(spacing: isTight ? 7 : 12) {
                preview(isHovered && !reduceMotion)
                    .frame(height: 61)
                    .padding(.horizontal, 6)
                Text(title).font(.body.weight(isChosen ? .semibold : .medium)).lineLimit(1)
            }
            .padding(.top, isTight ? 20 : 25)
            .padding(.bottom, isTight ? 9 : 14)
            .frame(maxWidth: .infinity)
            .background(isChosen ? Theme.accent.opacity(0.20) : Color.primary.opacity(isHovered ? 0.07 : 0), in: shape)
            .overlay(shape.strokeBorder(isChosen ? Theme.accent : Color.primary.opacity(isHovered ? 0.10 : 0), lineWidth: isChosen ? 1.5 : 1))
            .overlay(alignment: .topTrailing) {
                if isChosen {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Theme.onIce, Theme.ice)
                        .font(.system(size: isTight ? 15 : 17))
                        .padding(isTight ? 4 : 7)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .isCheckedAs(title)
        // The space between the rows belongs to the card, so that scrolling to it leaves its outline clear of the edge.
        .padding(.vertical, isTight ? 2 : 5)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The ninety-nine keys as small plates. At rest they show the effect's mark; under the pointer they play the effect as it was filmed on
/// the keyboard. See `S99EffectMotion`.
struct EffectThumbnail: View {
    let lighting: S99LightingState
    let isPlaying: Bool
    /// Seconds into the effect, for a picture of one moment.
    var moment: Double?
    /// When the pointer came and when it went again.
    @State private var began: Date?
    @State private var ended: Date?

    var body: some View {
        // Read here and always: SwiftUI does not follow a state that was only looked at while playing.
        let began = began, ended = ended
        let mark = S99EffectMotion.atRest(for: lighting), start = moment ?? S99EffectMotion.typicalMoment(of: lighting)
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !isPlaying)) { timeline in
            // After the pointer has gone the film holds still while it fades.
            let played = began.map { max(0, (ended ?? timeline.date).timeIntervalSince($0)) } ?? 0
            MiniKeyboard(mark: mark, film: S99EffectMotion.lights(for: lighting, time: start + played), share: isPlaying || moment != nil ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.2), value: isPlaying)
        .onChange(of: isPlaying) { _, plays in
            if plays { self.began = Date() }
            self.ended = plays ? nil : Date()
        }
        .accessibilityHidden(true)
    }
}

/// Two pictures of the keys, one fading into the other.
private struct MiniKeyboard: View, Animatable {
    let mark, film: [S99EffectMotion.Light?]
    /// How much of the film is seen, 0...1.
    var share: Double
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double {
        get { share }
        set { share = newValue }
    }

    /// The part of the picture with keys in it.
    private static let keys = S99ArtworkGeometry.keycaps.map(\.base).reduce(CGRect.null) { $0.union($1) }

    var body: some View {
        Canvas { context, size in draw(in: context, size) }
            .aspectRatio(Self.keys.width / Self.keys.height, contentMode: .fit)
    }

    private func draw(in context: GraphicsContext, _ size: CGSize) {
        let scale = size.width / Self.keys.width
        var lit: [(Path, Color)] = []
        for (cap, lights) in zip(S99ArtworkGeometry.keycaps, zip(mark, film)) {
            let rect = cap.base.offsetBy(dx: -Self.keys.minX, dy: -Self.keys.minY).insetBy(dx: 5, dy: 5).scaled(scale)
            let plate = Path(roundedRect: rect, cornerRadius: 1.3)
            context.fill(plate, with: .color(MiniKeys.plate(scheme)))
            if let hue = hue(lights.0, lights.1) { lit.append((plate, hue)) }
        }
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: 2.6))
            glow.opacity = scheme == .dark ? 0.55 : 0.35
            for (plate, hue) in lit { glow.fill(plate, with: .color(hue)) }
        }
        for (plate, hue) in lit { context.fill(plate, with: .color(hue)) }
    }

    /// Little light means a thin colour, not a dark one: these plates also lie on a white panel.
    private func hue(_ mark: S99EffectMotion.Light?, _ film: S99EffectMotion.Light?) -> Color? {
        let one = mark.map { MiniKeys.opacity($0.level) * (1 - share) } ?? 0, other = film.map { MiniKeys.opacity($0.level) * share } ?? 0
        guard one + other > 0.001 else { return nil }
        func part(_ path: KeyPath<S99RGBColor, UInt8>) -> Double {
            (one * Double(mark?.color[keyPath: path] ?? 0) + other * Double(film?.color[keyPath: path] ?? 0)) / (one + other) / 255
        }
        return Color(.sRGB, red: part(\.r), green: part(\.g), blue: part(\.b), opacity: one + other)
    }
}

/// The long lamp between its neighbours, for choosing what it does.
struct LightBarThumbnail: View {
    let bar: S99LightBarState
    let isPlaying: Bool
    /// When the pointer came.
    @State private var began: Date?
    @Environment(\.colorScheme) private var scheme

    private static let part = CGRect(x: 1526.7 - 250, y: 112, width: 500, height: 196)

    var body: some View {
        // Read here and always: SwiftUI does not follow a state that was only looked at while playing.
        let began = began
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !isPlaying)) { timeline in
            let time = S99EffectMotion.typicalMoment(of: bar) + (isPlaying ? began.map { max(0, timeline.date.timeIntervalSince($0)) } ?? 0 : 0)
            Canvas { context, size in
                let scale = size.width / Self.part.width
                for cap in S99ArtworkGeometry.keycaps where cap.base.intersects(Self.part) {
                    let rect = cap.base.offsetBy(dx: -Self.part.minX, dy: -Self.part.minY).insetBy(dx: 4, dy: 4).scaled(scale)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2.2), with: .color(MiniKeys.plate(scheme)))
                }
                let lamp = S99ArtworkGeometry.lightBar.offsetBy(dx: -Self.part.minX, dy: -Self.part.minY).scaled(scale).insetBy(dx: -1.4, dy: 0)
                let lens = Path(roundedRect: lamp, cornerRadius: lamp.width / 2)
                context.fill(lens, with: .color(MiniKeys.plate(scheme)))
                func paint(_ layer: GraphicsContext, spread: CGFloat) {
                    for i in 0..<40 {
                        let y = (Double(i) + 0.5) / 40
                        guard let light = S99EffectMotion.barLight(for: bar, at: y, time: time) else { continue }
                        layer.fill(Path(CGRect(x: lamp.minX - spread, y: lamp.minY + CGFloat(i) * lamp.height / 40 - 0.3, width: lamp.width + 2 * spread, height: lamp.height / 40 + 0.6)), with: .color(Color(light.color).opacity(MiniKeys.opacity(light.level))))
                    }
                }
                context.drawLayer { glow in glow.addFilter(.blur(radius: 5)); paint(glow, spread: 3) }
                context.drawLayer { lamp in lamp.clip(to: lens); paint(lamp, spread: 0) }
            }
        }
        .aspectRatio(Self.part.width / Self.part.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .onChange(of: isPlaying) { _, plays in self.began = plays ? Date() : nil }
        .accessibilityHidden(true)
    }
}

enum MiniKeys {
    /// From the lamp's light to how strongly its colour covers the plate. The eye sees half the light as much more than half; a little
    /// less so here, as the unlit plate is not black.
    static func opacity(_ level: Double) -> Double { 0.94 * pow(level, 1 / 1.5) }

    static func plate(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.33, green: 0.41, blue: 0.60).opacity(0.50) : Color(red: 0.40, green: 0.47, blue: 0.66).opacity(0.28)
    }
}
