import Foundation

/// Approximates each built-in effect, on the keyboard picture: as seen on an S99 Pro where
/// that was checked, otherwise as the printed manual describes it. (The manual and VGN HUB give some
/// effects each other's names.)
/// The real animation runs in the keyboard's firmware; this only conveys its character.
public enum S99LightingPreview {
    /// Colour of a key's lamp, or nil when it is dark. See `S99RGBColor.onPlate` for what it lights up.
    /// - Parameters:
    ///   - u: horizontal position, 0...1
    ///   - v: vertical position, 0...1
    ///   - time: seconds since the preview started
    public static func color(
        for lighting: S99LightingState,
        key index: Int,
        u: Double,
        v: Double,
        time: Double
    ) -> S99RGBColor? {
        guard lighting.enabled, lighting.mode != .off, lighting.brightness > 0 else { return nil }
        let power = [0, 0.34, 0.55, 0.78, 1.0][min(4, lighting.brightness)]
        if lighting.mode == .customPerKey {
            guard let c = lighting.customPerKeyColors[index], c != .black else { return nil }
            return scale(c, power)
        }

        let t = time * (0.35 + 0.35 * Double(lighting.speed))
        // On the keyboard the default direction runs from right to left; +1 here means left to right.
        let direction = lighting.directionForward ? -1.0 : 1.0
        let phase = hash(index)
        var hue = u * 0.85 + v * 0.1
        var level = 1.0
        var fullColour = lighting.rainbowChroma || !lighting.mode.supportsColor

        switch lighting.mode {
        case .constant, .off, .customPerKey:
            break
        case .wave:
            hue = u - direction * t * 0.3
            if !fullColour { level = 0.2 + 0.8 * wave(u * 1.3 - direction * t * 0.4) }
        case .flyingClouds:
            // A front sweeps across; what it has passed goes dark.
            let front = fract(t * 0.24) * 1.75
            let behind = front - (direction > 0 ? u : 1 - u)
            level = behind < 0 ? 0 : exp(-behind / 0.26)
            hue = u * 0.55 + floor(t * 0.24) * 0.21
        case .windingPath:
            // Circles the middle of the keyboard.
            let turn = atan2((v - 0.5) * 0.8, u - 0.5) / (2 * .pi) + direction * t * 0.18
            hue = turn
            level = 0.12 + 0.88 * pow(1 - fract(turn), 1.6)
        case .lightTrial:
            // One plain colour that slowly changes.
            hue = time / (period(of: lighting) ?? 15)
            fullColour = true
        case .breathing:
            let breath = time / (period(of: lighting) ?? 4)
            hue = floor(breath + 0.5) * 0.17
            level = pow(wave(breath + 0.25), 1.4)
        case .snowTrace:
            // A pressed key lights up, then fades in place.
            level = 0
            for step in presses(t, every: 0.36, keeping: 7) where step.cap.index == index {
                level = max(level, exp(-step.age * 0.75))
            }
            hue = phase
        case .ripple:
            // A ring spreads from the pressed key.
            level = 0
            for drop in presses(t, every: 1.5, keeping: 2) {
                let distance = hypot((u - drop.u) * 2.6, v - drop.v)
                let ring = exp(-pow((distance - drop.age * 1.9) / 0.24, 2)) * max(0, 1 - drop.age * 0.55)
                if ring > level { level = ring; hue = drop.seed }
            }
        case .galloping:
            // From the pressed key, light races along its row to both ends.
            level = 0
            for start in presses(t, every: 0.95, keeping: 2) where abs(v - start.v) < 0.055 {
                let behind = start.age * 0.95 - abs(u - start.u)
                let glow = behind < 0 ? 0 : exp(-behind / 0.17)
                if glow > level { level = glow; hue = start.seed }
            }
        case .undercurrent:
            // Random clusters of keys well up and sink again.
            let cluster = Int(u * 9) &* 7 &+ Int(v * 4) &* 131
            let swell = t * 0.42 + hash(cluster &+ 11)
            let round = Int(floor(swell))
            level = hash(cluster &+ round &* 57) > 0.45 ? pow(sin(.pi * fract(swell)), 1.6) : 0.05
            hue = hash(round &* 19 &+ cluster / 3)
        case .blooming:
            // Every key twinkles in its own colour.
            level = 0.12 + 0.88 * pow(wave(t * (0.45 + 0.5 * hash(index &+ 77)) + phase), 2)
            hue = phase
        case .meteor:
            // Whole rows light in turn from top to bottom, each in one colour.
            let row = Double(Int(v * 6))
            let place = t * 0.42 - row / 6
            level = pow(1 - fract(place), 2.4)
            hue = row * 0.13 + floor(place) * 0.27
        case .wingsSpread:
            // Two wings beat up and down from the middle.
            let span = abs(u - 0.5) * 2
            let wing = 0.52 - 0.40 * sin(2 * .pi * t * 0.30) * (span * 1.25 - 0.28)
            level = exp(-pow((v - wing) / 0.13, 2))
            hue = 0.5 + span * 0.35
        case .endlessFlow:
            // Opens from the middle of the keyboard and gathers again.
            let distance = hypot((u - 0.5) * 1.7, v - 0.5)
            let reach = 0.12 + 0.86 * wave(t * 0.26 - 0.25)
            level = distance < reach ? 1 - 0.55 * (reach - distance) : exp(-(distance - reach) / 0.05)
            hue = distance * 0.9
        case .fallingRain:
            let column = Int(u * 22)
            level = pow(fract(v * 0.7 - t * 0.55 + hash(column)), 5)
            hue = hash(column &+ 5)
        case .bothSides:
            // Swings from side to side with a slanted edge.
            let centre = 0.5 + 0.44 * sin(2 * .pi * t * 0.22)
            level = exp(-pow((u + (v - 0.5) * 0.28 - centre) / 0.17, 2))
            hue = u * 0.85
        case .united:
            // Steady while nobody types; the keyboard deepens the colour with typing speed.
            hue = 0.60
        case .fastFurious:
            // Colours spread to all sides from around I, O and P.
            let distance = hypot((u - 0.516) * 2.67, v - 0.454)
            hue = 0.95 - distance * 0.42 + t * 0.22
        }
        let base = fullColour ? spectrum(hue) : lighting.color
        return shade(base, level * power)
    }

    /// Seconds for one round of an effect that changes the whole board together, timed on the keyboard at
    /// speed 2. A round starts red, or at full brightness for the breathing effect.
    public static func period(of lighting: S99LightingState) -> Double? {
        switch lighting.mode {
        case .lightTrial: return 15 / pace(lighting.speed)
        case .breathing: return 4 / pace(lighting.speed)
        default: return nil
        }
    }

    /// How much faster than speed 2 an effect runs.
    static func pace(_ speed: Int) -> Double { (0.35 + 0.35 * Double(speed)) / 1.05 }

    /// Keys struck at a steady pace, newest first. `age` counts strokes since each one.
    private static func presses(
        _ t: Double, every interval: Double, keeping count: Int
    ) -> [(cap: S99KeycapGeometry, u: Double, v: Double, age: Double, seed: Double)] {
        let caps = S99ArtworkGeometry.keycaps, size = S99ArtworkGeometry.size
        let now = t / interval
        return (0..<count).map { back in
            let stroke = Int(floor(now)) - back
            let cap = caps[Int(hash(stroke &* 13 &+ 5) * Double(caps.count)) % caps.count]
            return (cap, cap.base.midX / size.width, cap.base.midY / size.height, now - Double(stroke), hash(stroke &+ 101))
        }
    }

    static func shade(_ c: S99RGBColor, _ level: Double) -> S99RGBColor? {
        level < 0.03 ? nil : scale(c, level)
    }

    private static func scale(_ c: S99RGBColor, _ k: Double) -> S99RGBColor {
        func s(_ v: UInt8) -> UInt8 { UInt8(min(255, max(0, Double(v) * k))) }
        return S99RGBColor(r: s(c.r), g: s(c.g), b: s(c.b))
    }

    static func wave(_ x: Double) -> Double { 0.5 + 0.5 * sin(2 * .pi * x) }
    static func fract(_ x: Double) -> Double { x - floor(x) }

    /// Stable pseudo-random value in 0..<1.
    private static func hash(_ n: Int) -> Double {
        fract(sin(Double(n) * 12.9898 + 4.1414) * 43758.5453)
    }

    /// Fully saturated colour for a hue in turns.
    static func spectrum(_ hue: Double) -> S99RGBColor {
        let h = fract(hue) * 6
        func byte(_ x: Double) -> UInt8 { UInt8(255 * max(0, min(1, x))) }
        return S99RGBColor(r: byte(abs(h - 3) - 1), g: byte(2 - abs(h - 2)), b: byte(2 - abs(h - 4)))
    }
}

/// The way of the crest of moonlight in the showcase, a light of the app's own that the keyboard does not have.
public enum S99MoonPath {
    /// Where the crest is, 0...1 from left to right, and how strongly it shows: it rises and sets beyond the edges.
    public static func crest(at time: Double) -> (u: Double, strength: Double) {
        let u = S99LightingPreview.fract(time / 17 + 0.36) * 1.36 - 0.18
        return (u, max(0, min(1, min(u + 0.12, 1.12 - u) / 0.2)))
    }

    /// Height of the line it follows, 0...1 from top to bottom.
    public static func v(at u: Double, _ time: Double) -> Double { 0.585 + 0.115 * sin(2 * .pi * (u * 1.25 - time * 0.021 - 0.08)) }
}
