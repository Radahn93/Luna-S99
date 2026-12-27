import Foundation

/// The long lamp between the Backspace column and the number pad.
///
/// Which bytes hold these settings comes from VGN HUB's own (unused) side light setters. The numbers were
/// confirmed on an S99 Pro with firmware 1.14; they differ from the order printed in the manual.
public enum S99LightBarMode: UInt8, CaseIterable, Identifiable, Codable, Sendable {
    /// In the manual's order.
    case flow = 0, neon = 1, constant = 3, breathing = 2, off = 4
    public var id: UInt8 { rawValue }

    public var displayName: String {
        switch self {
        case .flow: return "流光"
        case .neon: return "霓虹"
        case .constant: return "常亮"
        case .breathing: return "呼吸"
        case .off: return "关灯"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .flow: return "water.waves"
        case .neon: return "rainbow"
        case .constant: return "sun.max"
        case .breathing: return "circle.dotted"
        case .off: return "lightbulb.slash"
        }
    }

    // From the table in the manual.
    public var supportsBrightness: Bool { self != .off }
    public var supportsSpeed: Bool { self == .flow || self == .neon || self == .breathing }
    public var supportsColor: Bool { self == .flow || self == .constant || self == .breathing }
}

public struct S99LightBarState: Codable, Equatable, Sendable {
    public var rawMode: UInt8 = 0
    public var brightness = 4       // 0...4
    public var speed = 2            // 0...4, stored inverted like the key lighting
    public var rainbow = true
    public var rawColor: UInt8 = 0

    public init() {}

    public var mode: S99LightBarMode? {
        get { S99LightBarMode(rawValue: rawMode) }
        set { if let newValue { rawMode = newValue.rawValue } }
    }

    /// The seven colours the bar can show, as seen on the keyboard.
    public static let palette: [(name: String, color: S99RGBColor)] = [
        ("红", S99RGBColor(hex: "#FF1E1E")), ("黄", S99RGBColor(hex: "#FF9A00")), ("亮黄", S99RGBColor(hex: "#FFEB1E")),
        ("绿", S99RGBColor(hex: "#1EDC3C")), ("浅蓝", S99RGBColor(hex: "#28C8FF")), ("深蓝", S99RGBColor(hex: "#1E3CFF")),
        ("紫", S99RGBColor(hex: "#A032FF"))
    ]
    static let brightYellow: UInt8 = 2

    public var color: S99RGBColor { Self.palette[min(Int(rawColor), Self.palette.count - 1)].color }

    public var isOff: Bool { brightness == 0 || mode == .off }

    /// - Parameter brightness: used when the bar was off
    public mutating func select(_ mode: S99LightBarMode, brightness restored: Int) {
        guard mode != .off else {
            // Written from the host, mode 4 only stops the animation and leaves the last frame lit.
            // A steady colour at zero brightness is really dark.
            rawMode = S99LightBarMode.constant.rawValue
            brightness = 0
            return
        }
        rawMode = mode.rawValue
        if brightness == 0 { brightness = max(1, restored) }
    }

    /// What the bar shows for a moment after the cable is plugged in.
    public static func cableSignal(from current: S99LightBarState) -> S99LightBarState {
        var bar = current
        bar.rawMode = S99LightBarMode.constant.rawValue
        bar.brightness = 4
        bar.rainbow = false
        bar.rawColor = brightYellow
        return bar
    }

    static let bytes = (mode: 26, brightness: 29, speed: 30, rainbow: 31, color: 32)

    public init(functionBuffer buf: [UInt8]) {
        guard buf.count > Self.bytes.color else { return }
        rawMode = buf[Self.bytes.mode]
        brightness = min(4, Int(buf[Self.bytes.brightness]))
        speed = max(0, 4 - Int(buf[Self.bytes.speed]))
        rainbow = buf[Self.bytes.rainbow] != 0
        rawColor = buf[Self.bytes.color]
    }

    /// The bytes to change so that the bar shows this, given the keyboard's present settings.
    public func changes(from buf: [UInt8]) -> [Int: UInt8] {
        guard buf.count > Self.bytes.color else { return [:] }
        let current = S99LightBarState(functionBuffer: buf)
        var changes: [Int: UInt8] = [:]
        if rawMode != current.rawMode { changes[Self.bytes.mode] = rawMode }
        if brightness != current.brightness { changes[Self.bytes.brightness] = UInt8(min(4, max(0, brightness))) }
        if speed != current.speed { changes[Self.bytes.speed] = UInt8(min(4, max(0, 4 - speed))) }
        if rainbow != current.rainbow { changes[Self.bytes.rainbow] = rainbow ? 1 : 0 }
        if rawColor != current.rawColor { changes[Self.bytes.color] = rawColor }
        return changes
    }

    /// Puts the bar back after a signal, except for what somebody has set in the meantime.
    public func changes(from buf: [UInt8], endingSignal signal: S99LightBarState) -> [Int: UInt8] {
        let since = signal.changes(from: buf)
        return changes(from: buf).filter { since[$0.key] == nil }
    }

    /// Seconds for one round, timed on the keyboard at speed 2; see `S99LightingPreview.period(of:)`.
    public var period: Double? {
        switch mode {
        case .neon: return 12 / S99LightingPreview.pace(speed)
        case .breathing: return 4 / S99LightingPreview.pace(speed)
        default: return nil
        }
    }

    /// Colour of the lamp at a point along its length for the picture on screen.
    /// - Parameter y: 0 at the top, 1 at the bottom
    public func previewColor(at y: Double, time: Double) -> S99RGBColor? {
        guard let mode, mode != .off, brightness > 0 else { return nil }
        let power = [0, 0.34, 0.55, 0.78, 1.0][min(4, brightness)]
        let t = time * (0.35 + 0.35 * Double(speed))
        let own = { (hue: Double) in rainbow ? S99LightingPreview.spectrum(hue) : color }
        switch mode {
        case .flow:
            // The whole bar stays lit; a swell of brightness climbs from the bottom to the top.
            return S99LightingPreview.shade(own(y * 0.6 + t * 0.16), power * (0.30 + 0.70 * pow(S99LightingPreview.wave(y * 0.9 + t * 0.42), 1.3)))
        case .neon: return S99LightingPreview.shade(S99LightingPreview.spectrum(time / (period ?? 12)), power)
        case .constant: return S99LightingPreview.shade(rainbow ? S99LightingPreview.spectrum(y * 0.85) : color, power)
        case .breathing:
            let breath = time / (period ?? 4)
            return S99LightingPreview.shade(own(floor(breath + 0.5) * 0.17), power * pow(S99LightingPreview.wave(breath + 0.25), 1.4))
        case .off: return nil
        }
    }
}

/// What the light bar flashes when the keyboard changes connection.
public struct S99ConnectionCue: Equatable, Sendable {
    public let color: S99RGBColor

    /// The manual gives 2.4G green, Bluetooth 1 blue, 2 purple and 3 cyan. It has none for the cable: the
    /// keyboard shows nothing there, so yellow, one of the bar's own seven colours, is this app's choice.
    public init?(mode: S99ConnectionMode, productName: String) {
        switch mode {
        case .disconnected: return nil
        case .wired: color = S99LightBarState.palette[Int(S99LightBarState.brightYellow)].color
        case .dongle24G: color = S99RGBColor(hex: "#18E05A")
        case .bluetoothLE:
            switch productName.last {
            case "2": color = S99RGBColor(hex: "#A24BFF")
            case "3": color = S99RGBColor(hex: "#19E0E6")
            default: color = S99RGBColor(hex: "#2F7BFF")
            }
        }
    }
}
