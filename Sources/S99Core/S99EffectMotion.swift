import Foundation

/// The effects as the small keyboards on the lighting page play them: replayed from recordings of an S99 Pro, see
/// `S99EffectRecordings`. The large picture has its own, freer version in `S99LightingPreview`.
///
/// Recorded were speed 4 and one colour. Lower speeds stretch the time; effects of one colour are shown in Tiffany blue
/// whatever the keyboard is set to, so that the cards form one family.
public enum S99EffectMotion {
    public struct Light: Equatable, Sendable {
        public let color: S99RGBColor
        /// Share of the lamp's full light, 0...1, before any correction for the eye.
        public let level: Double
        init(_ color: S99RGBColor, _ level: Double = 1) { self.color = color; self.level = min(1, level) }
    }

    /// Tiffany blue, as bright as a lamp.
    public static let tiffany = S99RGBColor(hex: "#2CECE2")
    /// Tiffany blue and its neighbours, from mint to indigo: for whatever has to differ on a card that stands still.
    public static let family: [S99RGBColor] = [S99RGBColor(hex: "#5CF5B8"), tiffany, S99RGBColor(hex: "#4DB4FF"), S99RGBColor(hex: "#4A78FF"), S99RGBColor(hex: "#786BFA")]
    /// 众志成城 has a colour of its own, which cannot be changed.
    static let unitedRed = S99RGBColor(hex: "#FF2034")
    /// The same red on a card at rest, paler so that it does not stand out among the blue ones.
    static let quietRed = S99RGBColor(hex: "#DE6675")

    // MARK: - Keys

    /// Every key's light at a moment, in the order of `S99ArtworkGeometry.keycaps`.
    /// - Parameter time: seconds since a round began
    public static func lights(for lighting: S99LightingState, time: Double) -> [Light?] {
        let mode = lighting.mode, rounds = S99EffectRecordings.rounds, t = max(0, time) / stretch(mode, speed: lighting.speed)
        /// How far each key is into its round.
        func since(_ starts: [UInt8], _ round: Double, reversible: Bool = false) -> [Double] {
            let way = reversible && !lighting.directionForward ? -1.0 : 1.0
            return starts.map { fract(t / round - way * Double($0) / 100) }
        }
        func rainbow(_ starts: [UInt8], _ round: Double) -> [Light?] {
            starts.map { Light(blend(S99EffectRecordings.rainbow, t / round + Double($0) / 100)) }
        }
        switch mode {
        case .off: return caps.map { _ in nil }
        case .constant: return caps.map { _ in Light(tiffany) }
        case .united: return caps.map { _ in Light(unitedRed) }
        case .customPerKey:
            return caps.map { cap in lighting.customPerKeyColors[cap.index].flatMap(painted) }
        case .wave:
            return since(S99EffectRecordings.waveStarts, rounds.wave, reversible: true).map { shown(swell($0, peak: 0.146, low: 0.13)) }
        case .windingPath:
            return since(S99EffectRecordings.pathStarts, rounds.path, reversible: true).map { shown(swell($0, peak: 0.396, low: 0.16)) }
        case .flyingClouds:
            return since(S99EffectRecordings.cloudStarts, rounds.clouds, reversible: true).map { shown(flare($0, rise: 0.08, end: 0.52)) }
        case .undercurrent:
            return since(S99EffectRecordings.undercurrentStarts, rounds.undercurrent).map { shown(flare($0, rise: 0.03, end: 0.57)) }
        case .fallingRain:
            return since(S99EffectRecordings.rainStarts, rounds.rain).map { shown(flare($0, rise: 0.02, end: 0.32)) }
        case .breathing:
            let light = shown(breath(fract(t / rounds.breathing)))
            return caps.map { _ in light }
        case .wingsSpread: return play(wings, at: t / rounds.wings)
        case .endlessFlow: return play(flow, at: t / rounds.flow)
        case .bothSides:
            return zip(S99EffectRecordings.sidesThere, S99EffectRecordings.sidesBack).map { there, back in
                let passes = [there, back].map { (t - Double($0) / 100).truncatingRemainder(dividingBy: rounds.sides) }.map { $0 < 0 ? $0 + rounds.sides : $0 }
                return shown(passes.map { flare($0, rise: 0.016, end: 0.36) }.max() ?? 0)
            }
        case .lightTrial:
            let light = Light(blend(S99EffectRecordings.rainbow, t / rounds.trial))
            return caps.map { _ in light }
        case .meteor: return rainbow(S99EffectRecordings.meteorStarts, rounds.meteor)
        case .blooming: return rainbow(S99EffectRecordings.bloomingStarts, rounds.blooming)
        case .fastFurious: return rainbow(S99EffectRecordings.furiousStarts, rounds.furious)
        case .snowTrace, .ripple, .galloping:
            let typing = S99EffectRecordings.typing[mode] ?? (length: 1, strokes: [])
            let now = t.truncatingRemainder(dividingBy: typing.length)
            let strokes = typing.strokes.compactMap { stroke in
                S99ArtworkGeometry.keycap(stroke.key).map { (key: $0, age: now >= stroke.at ? now - stroke.at : now - stroke.at + typing.length) }
            }
            return caps.map { cap in shown(strokes.map { afterglow($0.age - delay(from: $0.key, to: cap, mode), held: mode == .snowTrace ? 0.10 : 0.04) }.max() ?? 0) }
        }
    }

    // MARK: - At rest

    /// What a card shows until the pointer comes: the effect's mark, which need not be a moment of the film. Most films have a moment
    /// that says enough. The others are drawn, as the cards would be alike or of many colours; only 众志成城 is red here as well.
    public static func atRest(for lighting: S99LightingState) -> [Light?] {
        let frame = lights(for: lighting, time: typicalMoment(of: lighting))
        func ofTheFamily(_ starts: [UInt8], from first: Double = 0, over span: Double = 1) -> [Light?] {
            starts.map { Light(blend(family, at: fract(Double($0) / 100 - first) / span)) }
        }
        switch lighting.mode {
        // The recorded slope from dark to light, but over the whole range.
        case .wave, .windingPath:
            let levels = frame.map { $0?.level ?? 0 }, low = levels.min() ?? 0, high = levels.max() ?? 1
            return levels.map { Light(tiffany, 0.03 + 0.97 * pow(($0 - low) / max(0.01, high - low), 1.7)) }
        case .united: return caps.map { _ in Light(quietRed) }
        // One colour after the other, laid side by side.
        case .lightTrial:
            let left = caps.map(\.base.minX).min() ?? 0, width = (caps.map(\.base.maxX).max() ?? 1) - left
            return caps.map { cap in Light([family[0], family[1], family[2], family[4]][min(3, Int((cap.base.midX - left) / width * 4))]) }
        // Where the film has the rainbow. The six rows share the whole family.
        case .meteor: return ofTheFamily(S99EffectRecordings.meteorStarts, from: 0.19, over: 0.63)
        case .blooming: return ofTheFamily(S99EffectRecordings.bloomingStarts)
        case .fastFurious: return ofTheFamily(S99EffectRecordings.furiousStarts)
        default: return frame
        }
    }

    /// Where playing begins: a moment that shows what the effect is about.
    public static func typicalMoment(of lighting: S99LightingState) -> Double {
        let recorded: Double
        switch lighting.mode {
        case .flyingClouds: recorded = 0.09
        // Getting brighter and looking half as bright as 常亮 (a third of the light, see `MiniKeys.opacity`), or the two cards are alike.
        case .breathing: recorded = 0.155 * S99EffectRecordings.rounds.breathing
        case .lightTrial: recorded = 0.20 * S99EffectRecordings.rounds.trial
        case .bothSides: recorded = 0.86
        case .wingsSpread: recorded = 0.27
        case .endlessFlow: recorded = 1.42
        case .wave: recorded = 0.16
        case .snowTrace: recorded = 0.05
        case .ripple: recorded = 0.62
        case .galloping: recorded = 0.05
        default: recorded = 0
        }
        return recorded * stretch(lighting.mode, speed: lighting.speed)
    }

    /// How many times longer a round lasts than in the recordings. At speed 2 breathing takes 4 s and 光之审判 15 s.
    static func stretch(_ mode: S99LightingMode, speed: Int) -> Double {
        guard mode.supportsSpeed else { return 1 }
        return 1 + Double(4 - min(4, max(0, speed))) * (mode == .lightTrial ? 0.72 : 0.95)
    }

    // MARK: - Light bar

    /// The lamp's light at a point along its length.
    /// - Parameter y: 0 at the top, 1 at the bottom
    public static func barLight(for bar: S99LightBarState, at y: Double, time: Double) -> Light? {
        guard let mode = bar.mode, mode != .off, bar.brightness > 0 else { return nil }
        // Two recordings of 霓虹 give 10.3 s at speed 4 and 12.35 s at speed 2.
        let t = max(0, time) / (1 + 0.1 * Double(4 - min(4, max(0, bar.speed))))
        switch mode {
        // The colours climb: what the bottom shows reaches the top 0.42 s later.
        case .flow: return Light(blend(S99EffectRecordings.flowRainbow, (t + 0.42 * y - 0.063) / 2.067))
        case .neon: return Light(blend(S99EffectRecordings.barRainbow, t / 10.283))
        case .constant:
            let colours = S99EffectRecordings.steadyBar, place = min(1, max(0, y)) * Double(colours.count - 1), i = min(colours.count - 2, Int(place))
            return Light(mix(colours[i], colours[i + 1], place - Double(i)))
        // From one brightest moment to the next: 4 s at speed 2.
        case .breathing: return shown(breath(fract(t / (4 / 1.2))))
        case .off: return nil
        }
    }

    public static func typicalMoment(of bar: S99LightBarState) -> Double {
        switch bar.mode {
        case .breathing: return 1.4
        case .flow: return 0.95
        default: return 0.3
        }
    }

    // MARK: - Shapes of light over a round

    /// Up and down in straight lines, never dark.
    private static func swell(_ phase: Double, peak: Double, low: Double) -> Double {
        let away = abs(fract(phase - peak + 0.5) - 0.5) * 2
        return 1 - (1 - low) * away
    }

    /// On at once, then fading in a straight line.
    private static func flare(_ x: Double, rise: Double, end: Double) -> Double {
        x < rise ? x / rise : max(0, (end - x) / (end - rise))
    }

    /// Up and down in straight lines, with a short rest in the dark.
    private static func breath(_ phase: Double) -> Double { max(0, 1 - abs(phase - 0.44) / 0.44) }

    private static func afterglow(_ age: Double, held: Double) -> Double {
        age < 0 ? 0 : age < held ? 1 : max(0, 1 - (age - held) / 0.18)
    }

    /// How long the light takes from a pressed key to another one.
    private static func delay(from key: S99KeycapGeometry, to other: S99KeycapGeometry, _ mode: S99LightingMode) -> Double {
        let dx = abs(other.base.midX - key.base.midX), dy = abs(other.base.midY - key.base.midY)
        switch mode {
        case .ripple: return Double(dx + dy) / 6500
        // Along the row only.
        case .galloping: return dy < 45 ? Double(dx) / 9000 : .infinity
        default: return other == key ? 0 : .infinity
        }
    }

    /// A dark colour is a full one with little light.
    private static func painted(_ colour: S99RGBColor) -> Light? {
        let seen = colour.onKeyboard, most = Double(max(seen.r, seen.g, seen.b))
        guard most > 5 else { return nil }
        func full(_ part: UInt8) -> UInt8 { UInt8(Double(part) / most * 255) }
        return Light(S99RGBColor(r: full(seen.r), g: full(seen.g), b: full(seen.b)), pow(most / 255, 2.2))
    }

    private static func shown(_ level: Double) -> Light? { level > 0.012 ? Light(tiffany, level) : nil }

    // MARK: - Recorded strips

    private static let caps = S99ArtworkGeometry.keycaps
    private static let wings = S99EffectRecordings.wingsStrips.map(levels), flow = S99EffectRecordings.flowStrips.map(levels)
    private static func levels(_ strip: String) -> [Double] { strip.utf8.map { Double($0 - 48) / 9 } }

    private static func play(_ strips: [[Double]], at round: Double) -> [Light?] {
        strips.map { strip in
            let place = fract(round) * Double(strip.count), i = Int(place) % strip.count
            return shown(strip[i] + (strip[(i + 1) % strip.count] - strip[i]) * (place - floor(place)))
        }
    }

    // MARK: - Colours

    private static func blend(_ colours: [UInt32], _ round: Double) -> S99RGBColor {
        let place = fract(round) * Double(colours.count), i = Int(place) % colours.count
        return mix(colours[i], colours[(i + 1) % colours.count], place - floor(place))
    }

    /// - Parameter place: 0 for the first colour, 1 for the last
    private static func blend(_ colours: [S99RGBColor], at place: Double) -> S99RGBColor {
        let place = min(1, max(0, place)) * Double(colours.count - 1), i = min(colours.count - 2, Int(place))
        func number(_ c: S99RGBColor) -> UInt32 { UInt32(c.r) << 16 | UInt32(c.g) << 8 | UInt32(c.b) }
        return mix(number(colours[i]), number(colours[i + 1]), place - Double(i))
    }

    private static func mix(_ a: UInt32, _ b: UInt32, _ share: Double) -> S99RGBColor {
        func part(_ shift: UInt32) -> UInt8 {
            let from = Double(a >> shift & 255), to = Double(b >> shift & 255)
            return UInt8((from + (to - from) * share).rounded())
        }
        return S99RGBColor(r: part(16), g: part(8), b: part(0))
    }

    private static func fract(_ x: Double) -> Double { x - floor(x) }
}
