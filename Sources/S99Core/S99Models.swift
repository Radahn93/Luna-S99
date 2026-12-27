import Foundation

// MARK: - Connection & Device Identity

public enum S99ConnectionMode: String, Codable, Equatable, Sendable {
    case disconnected = "disconnected"
    case wired = "wired"
    case dongle24G = "dongle24G"
    case bluetoothLE = "bluetoothLE"

    public var displayName: String {
        switch self {
        case .disconnected: return "未连接"
        case .wired: return "USB 有线"
        case .dongle24G: return "2.4G 接收器"
        case .bluetoothLE: return "蓝牙 BLE"
        }
    }

    /// Where there is little room.
    public var shortName: String {
        switch self {
        case .disconnected: return "未连接"
        case .wired: return "USB 有线"
        case .dongle24G: return "2.4G"
        case .bluetoothLE: return "蓝牙"
        }
    }

    /// True when the Weisheng 0xFF1C:0x0092 vendor HID channel is available
    public var supportsHardwareHID: Bool {
        self == .wired || self == .dongle24G
    }
}

public struct S99DetectedDevice: Identifiable, Equatable, Sendable {
    public let id: String
    public let productName: String
    public let vendorID: Int
    public let productID: Int
    public let transport: String
    public let mode: S99ConnectionMode
    public let hasVendorCollection: Bool
    public let maxInputReportSize: Int
    public let maxOutputReportSize: Int
    /// Where it is plugged in. The interfaces of one keyboard or receiver share it.
    public let locationID: Int

    /// The interface settings go through, on a keyboard this app knows the layout of.
    public var isControl: Bool {
        isS99 && mode.supportsHardwareHID && hasVendorCollection
            && maxInputReportSize >= S99Protocol.reportLengthWithID && maxOutputReportSize >= S99Protocol.reportLengthWithID
    }
    /// Every keyboard with this controller has the same two product numbers: S99, V98 Pro, N75 Pro, VXE75 and others. VGN HUB
    /// tells them apart by name, and so does this app, since a key table for one makes nonsense on another. (The number over
    /// Bluetooth has not been checked. Nothing is written there.)
    public var isS99: Bool {
        vendorID == S99Protocol.vendorID && productName.localizedCaseInsensitiveContains("S99")
            && (mode == .bluetoothLE || [S99Protocol.wiredProductID, S99Protocol.dongleProductID].contains(productID))
    }

    public init(
        id: String,
        productName: String,
        vendorID: Int,
        productID: Int,
        transport: String,
        mode: S99ConnectionMode,
        hasVendorCollection: Bool,
        maxInputReportSize: Int,
        maxOutputReportSize: Int,
        locationID: Int = 0
    ) {
        self.id = id
        self.productName = productName
        self.vendorID = vendorID
        self.productID = productID
        self.transport = transport
        self.mode = mode
        self.hasVendorCollection = hasVendorCollection
        self.maxInputReportSize = maxInputReportSize
        self.maxOutputReportSize = maxOutputReportSize
        self.locationID = locationID
    }
}

/// How the keyboard is connected, and whether its settings can be reached that way.
public struct S99Connection: Equatable, Sendable {
    public enum Problem: Equatable, Sendable {
        /// More than one of them on the same kind of connection, with nothing to tell them apart.
        case severalKeyboards
        case cannotOpen(Int32)
        /// Another keyboard with the same controller.
        case otherKeyboard(String)
    }

    public var mode = S99ConnectionMode.disconnected
    public var productName = "VGN S99"
    /// Set while settings can be read and written.
    public var session: S99SessionID?
    public var problem: Problem?

    public init(mode: S99ConnectionMode = .disconnected, productName: String = "VGN S99", session: S99SessionID? = nil, problem: Problem? = nil) {
        self.mode = mode
        self.productName = productName
        self.session = session
        self.problem = problem
    }

    /// Which interface to open, and what to say about the connection until then.
    /// The receiver stays plugged in while the keyboard is on Bluetooth, but a Bluetooth keyboard only shows up while
    /// it is really connected. The cable comes before both.
    static func choose(from devices: [S99DetectedDevice]) -> (control: S99DetectedDevice?, connection: S99Connection) {
        let controls = devices.filter(\.isControl), bluetooth = devices.first { $0.isS99 && $0.mode == .bluetoothLE }
        let mode: S99ConnectionMode = controls.contains { $0.mode == .wired } ? .wired : bluetooth != nil ? .bluetoothLE : controls.isEmpty ? .disconnected : .dongle24G
        switch mode {
        case .bluetoothLE: return (nil, S99Connection(mode: mode, productName: bluetooth?.productName ?? "VGN S99"))
        case .disconnected:
            let other = devices.first { !$0.isS99 }
            return (nil, S99Connection(problem: other.map { .otherKeyboard($0.productName) }))
        default:
            let own = controls.filter { $0.mode == mode }
            let name = own[0].productName
            if Set(own.map(\.locationID)).count > 1 { return (nil, S99Connection(mode: mode, productName: name, problem: .severalKeyboards)) }
            return (own[0], S99Connection(mode: mode, productName: name))
        }
    }
}

// MARK: - RGB Lighting Models

public struct S99RGBColor: Codable, Equatable, Hashable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        self.r = UInt8((rgb >> 16) & 0xFF)
        self.g = UInt8((rgb >> 8) & 0xFF)
        self.b = UInt8(rgb & 0xFF)
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", r, g, b)
    }

    /// How this colour looks on the keyboard as a whole: white comes out as a pale pink. Only for showing;
    /// the keyboard is always sent the colour itself.
    public var onKeyboard: S99RGBColor { pinker(green: 0.28, blue: 0.22) }

    /// The same colour where it falls on the plate and the sides of the keycaps, taken from a video of an
    /// S99 Pro in steady white: the lamps themselves are nearly white, what they light up is rose.
    public var onPlate: S99RGBColor { pinker(green: 0.52, blue: 0.40) }

    /// Only the white in a colour changes; pure colours stay as they are.
    private func pinker(green: Double, blue: Double) -> S99RGBColor {
        let white = Double(min(r, g, b))
        return S99RGBColor(r: r, g: UInt8(Double(g) - white * green), b: UInt8(Double(b) - white * blue))
    }

    public static let black = S99RGBColor(r: 0, g: 0, b: 0)
    public static let white = S99RGBColor(r: 255, g: 255, b: 255)
    public static let red = S99RGBColor(r: 255, g: 0, b: 0)
    public static let cyan = S99RGBColor(r: 0, g: 196, b: 255)

    /// Official Weisheng preset dynamic colors (Dc)
    public static let officialPresets: [S99RGBColor] = [
        S99RGBColor(hex: "#FF0000"),
        S99RGBColor(hex: "#00FF00"),
        S99RGBColor(hex: "#7F7F00"),
        S99RGBColor(hex: "#0000FF"),
        S99RGBColor(hex: "#7F007F"),
        S99RGBColor(hex: "#007F7F"),
        S99RGBColor(hex: "#FFFFFF")
    ]

    /// Official Weisheng per-key palette (Ic)
    public static let perKeyPalette: [S99RGBColor] = [
        S99RGBColor(hex: "#000000"),
        S99RGBColor(hex: "#FF0000"),
        S99RGBColor(hex: "#FFA500"),
        S99RGBColor(hex: "#FFFF00"),
        S99RGBColor(hex: "#00FF00"),
        S99RGBColor(hex: "#DA70D6"),
        S99RGBColor(hex: "#FFC0CB"),
        S99RGBColor(hex: "#6495ED"),
        S99RGBColor(hex: "#8A2BE2"),
        S99RGBColor(hex: "#87CEEB"),
        S99RGBColor(hex: "#98FB98"),
        S99RGBColor(hex: "#ADD8E6"),
        S99RGBColor(hex: "#FFC870"),
        S99RGBColor(hex: "#00008B"),
        S99RGBColor(hex: "#0000CD"),
        S99RGBColor(hex: "#FFFFE0")
    ]
}

/// All 20 official VGN S99 (Weisheng) RGB lighting modes extracted from VGN Web HUB (Bc)
public enum S99LightingMode: UInt8, CaseIterable, Identifiable, Codable, Sendable {
    case constant = 6        // 常亮 (cl)
    case wave = 1            // 随波逐流 (sbzl)
    case flyingClouds = 2    // 彩云纷飞 (cyff)
    case windingPath = 3     // 峰回路转 (fhlz)
    case lightTrial = 4      // 光之审判 (gzsp)
    case breathing = 5       // 呼吸 (hx)
    case snowTrace = 7       // 踏雪无痕 (txwh)
    case ripple = 8          // 泛起涟漪 (fqly)
    case galloping = 9       // 奔逸绝尘 (byjc)
    case undercurrent = 10   // 暗流涌动 (alyd)
    case blooming = 11       // 百花齐放 (bhqf)
    case meteor = 12         // 流星赶月 (lxgy)
    case wingsSpread = 13    // 大鹏展翅 (dpzc)
    case endlessFlow = 14    // 川流不息 (clbx)
    case fallingRain = 15    // 雨落纷纷 (ylff)
    case bothSides = 16      // 左右逢源 (zyfy)
    case united = 17         // 众志成城 (zzcc)
    case fastFurious = 18    // 速度激情 (sdjq)
    case customPerKey = 19   // 自定义单键灯效 (zdy)
    case off = 20            // 关闭 (close)

    public var id: UInt8 { rawValue }

    public var displayName: String {
        switch self {
        case .constant: return "常亮"
        case .wave: return "随波逐流"
        case .flyingClouds: return "彩云纷飞"
        case .windingPath: return "峰回路转"
        case .lightTrial: return "光之审判"
        case .breathing: return "呼吸"
        case .snowTrace: return "踏雪无痕"
        case .ripple: return "泛起涟漪"
        case .galloping: return "奔逸绝尘"
        case .undercurrent: return "暗流涌动"
        case .blooming: return "百花齐放"
        case .meteor: return "流星赶月"
        case .wingsSpread: return "大鹏展翅"
        case .endlessFlow: return "川流不息"
        case .fallingRain: return "雨落纷纷"
        case .bothSides: return "左右逢源"
        case .united: return "众志成城"
        case .fastFurious: return "速度激情"
        case .customPerKey: return "单键自定义"
        case .off: return "关闭"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .constant: return "sun.max.fill"
        case .wave: return "water.waves"
        case .flyingClouds: return "cloud.fill"
        case .windingPath: return "arrow.triangle.turn.up.right.diamond"
        case .lightTrial: return "rays"
        case .breathing: return "aqi.medium"
        case .snowTrace: return "snowflake"
        case .ripple: return "dot.radiowaves.left.and.right"
        case .galloping: return "wind"
        case .undercurrent: return "waveform.path"
        case .blooming: return "sparkles"
        case .meteor: return "sparkle"
        case .wingsSpread: return "bird"
        case .endlessFlow: return "arrow.right.arrow.left"
        case .fallingRain: return "cloud.rain"
        case .bothSides: return "arrow.left.and.right"
        case .united: return "square.grid.3x3.fill"
        case .fastFurious: return "bolt.fill"
        case .customPerKey: return "paintbrush.pointed.fill"
        case .off: return "lightbulb.slash"
        }
    }

    public var supportsSpeed: Bool {
        ![.constant, .bothSides, .united, .fastFurious, .customPerKey, .off].contains(self)
    }

    public var supportsDirection: Bool {
        [.wave, .flyingClouds, .windingPath].contains(self)
    }

    public var supportsColor: Bool {
        ![.lightTrial, .blooming, .meteor, .united, .fastFurious, .customPerKey, .off].contains(self)
    }

    public var supportsChroma: Bool {
        supportsColor
    }

    public var supportsBrightness: Bool {
        self != .off
    }

    /// Dark until a key is pressed.
    public var needsTyping: Bool { [.snowTrace, .ripple, .galloping].contains(self) }

    /// What sets an effect in motion.
    public enum Kind: CaseIterable, Sendable { case moving, typing, custom }

    public var kind: Kind {
        switch self {
        // Steady colours, chosen for the whole board or key by key.
        case .constant, .customPerKey: return .custom
        case .snowTrace, .ripple, .galloping: return .typing
        default: return .moving
        }
    }

    /// Every effect to choose from: some different characters first, and those with colours of their own at the very end, so that
    /// the cards before them share one colour.
    public static let gallery: [S99LightingMode] = {
        let first: [S99LightingMode] = [.wave, .breathing, .snowTrace, .endlessFlow, .customPerKey], last: [S99LightingMode] = [.meteor, .blooming, .united, .fastFurious]
        return first + allCases.filter { $0 != .off && !first.contains($0) && !last.contains($0) } + last
    }()
}

public struct S99LightingState: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    public var mode: S99LightingMode = .wave
    public var brightness: Int = 4       // 0...4
    public var speed: Int = 2            // UI 0...4 (wire is inverted 4...0)
    public var directionForward: Bool = true
    public var rainbowChroma: Bool = true
    public var color: S99RGBColor = S99RGBColor(hex: "#00C4FF")
    public var customPerKeyColors: [Int: S99RGBColor] = [:]

    public init() {}
}

// MARK: - Performance & Hardware Settings

public enum S99PollingRate: UInt8, CaseIterable, Identifiable, Codable, Sendable {
    case hz1000 = 0
    case hz500 = 1
    case hz250 = 2
    case hz125 = 3

    public var id: UInt8 { rawValue }
    public var label: String {
        switch self {
        case .hz1000: return "1000 Hz"
        case .hz500: return "500 Hz"
        case .hz250: return "250 Hz"
        case .hz125: return "125 Hz"
        }
    }
}

public enum S99SleepTimeout: Int, CaseIterable, Identifiable, Codable, Sendable {
    case off = 0
    case min1 = 1
    case min3 = 2
    case min5 = 3
    case min10 = 4
    case min30 = 5

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .off: return "关闭休眠"
        case .min1: return "1 分钟"
        case .min3: return "3 分钟"
        case .min5: return "5 分钟"
        case .min10: return "10 分钟"
        case .min30: return "30 分钟"
        }
    }

    /// Official Weisheng DormancyTimeArr wire pairs (uint16 seconds little-endian, 0xFFFF = disabled)
    public var wireBytes: (UInt8, UInt8) {
        switch self {
        case .off: return (255, 255)
        case .min1: return (60, 0)
        case .min3: return (180, 0)
        case .min5: return (44, 1)    // 300s
        case .min10: return (88, 2)   // 600s
        case .min30: return (8, 7)    // 1800s
        }
    }

    public static func fromWire(_ lo: UInt8, _ hi: UInt8) -> S99SleepTimeout {
        for item in Self.allCases {
            let pair = item.wireBytes
            if pair.0 == lo && pair.1 == hi { return item }
        }
        return .min3
    }
}

public struct S99PerformanceState: Codable, Equatable, Sendable {
    public var osModeIsMac: Bool = true
    public var pollingRate: S99PollingRate = .hz1000
    public var sleepTimeout: S99SleepTimeout = .min5
    public var lowLatencySmartSpeedX: Bool = false   // funcBuf[33]
    public var lockWinKey: Bool = false              // funcBuf[21]
    public var nkroEnabled: Bool = true              // funcBuf[20]: 0 = 6-key rollover, 1 = NKRO
    public var swapWASDArrows: Bool = false          // funcBuf[19]

    public init() {}
}

// MARK: - Keymap & Key Tuple (3-Byte Weisheng Format)

public struct S99KeyTuple: Codable, Equatable, Hashable, Sendable {
    public var b0: UInt8
    public var b1: UInt8
    public var b2: UInt8

    public init(_ b0: UInt8, _ b1: UInt8, _ b2: UInt8) {
        self.b0 = b0
        self.b1 = b1
        self.b2 = b2
    }

    public init(bytes: [UInt8]) {
        self.b0 = bytes.count > 0 ? bytes[0] : 0
        self.b1 = bytes.count > 1 ? bytes[1] : 0
        self.b2 = bytes.count > 2 ? bytes[2] : 0
    }

    public var bytes: [UInt8] { [b0, b1, b2] }

    /// VGN HUB reads a rapid-fire count of 255 as 0: until released.
    var normalized: S99KeyTuple { b0 == 20 && b2 == 255 ? S99KeyTuple(b0, b1, 0) : self }

    public static let disabled = S99KeyTuple(0, 0, 0)
    public static let fnKey = S99KeyTuple(160, 1, 0)

    public static func normalKey(hidUsage: UInt8, modifiers: UInt8 = 0) -> S99KeyTuple {
        S99KeyTuple(32, modifiers, hidUsage)
    }

    /// A single key. The keyboard stores modifiers as a bit rather than as their HID usage.
    public static func key(hidUsage: UInt8) -> S99KeyTuple {
        (224...231).contains(hidUsage)
            ? S99KeyTuple(32, 1 << (hidUsage - 224), 0)
            : normalKey(hidUsage: hidUsage)
    }

    public static func consumerMedia(usage16: UInt16) -> S99KeyTuple {
        S99KeyTuple(48, UInt8(usage16 & 0xFF), UInt8((usage16 >> 8) & 0xFF))
    }

    public static func mouseButton(mask: UInt8) -> S99KeyTuple {
        S99KeyTuple(16, mask, 0)
    }

    public static func systemPower(mask: UInt8) -> S99KeyTuple {
        S99KeyTuple(64, mask, 0)
    }

    public static func rapidFire(delayMs: UInt8, count: UInt8) -> S99KeyTuple {
        S99KeyTuple(20, delayMs, count)
    }

    public static func macro(index: UInt8, mode: S99MacroTriggerMode, repeatCount: UInt8 = 1) -> S99KeyTuple {
        switch mode {
        case .repeatCount:
            return S99KeyTuple(113, index, max(1, repeatCount))
        case .toggleLoop:
            return S99KeyTuple(112, index, 1)
        case .holdLoop:
            return S99KeyTuple(112, index, 2)
        }
    }

    public var isDisabled: Bool { b0 == 0 && b1 == 0 && b2 == 0 }
    public var isNormalKey: Bool { b0 == 32 && b1 == 0 }
    public var isComboKey: Bool { b0 == 32 && b1 != 0 }
    public var isMediaKey: Bool { b0 == 48 }
    public var isMouseKey: Bool { b0 == 16 }
    public var isPowerKey: Bool { b0 == 64 }
    public var isFnKey: Bool { b0 == 160 }
    public var isRapidFire: Bool { b0 == 20 }
    public var isMacro: Bool { b0 == 112 || b0 == 113 }

    /// Which macro this plays and how; nil for anything else. The keyboard knows macros by position only.
    public var macroTrigger: (index: Int, mode: S99MacroTriggerMode, repeatCount: Int)? {
        switch b0 {
        case 113: return (Int(b1), .repeatCount, max(1, Int(b2)))
        case 112: return (Int(b1), b2 == 2 ? .holdLoop : .toggleLoop, 1)
        default: return nil
        }
    }

    /// The same trigger for a macro that has moved to another position.
    public func movedMacro(to index: Int) -> S99KeyTuple { S99KeyTuple(b0, UInt8(clamping: index), b2) }

    public var shortDescription: String {
        if isDisabled { return "禁用" }
        if isFnKey { return "Fn" }
        if isNormalKey {
            return S99KeyCatalog.hidUsageName(b2)
        }
        if isComboKey {
            if b2 == 0, b1.nonzeroBitCount == 1 {
                return S99KeyCatalog.hidUsageName(224 + UInt8(b1.trailingZeroBitCount))
            }
            var parts: [String] = []
            if (b1 & 0x01) != 0 || (b1 & 0x10) != 0 { parts.append("⌃") }
            if (b1 & 0x02) != 0 || (b1 & 0x20) != 0 { parts.append("⇧") }
            if (b1 & 0x04) != 0 || (b1 & 0x40) != 0 { parts.append("⌥") }
            if (b1 & 0x08) != 0 || (b1 & 0x80) != 0 { parts.append("⌘") }
            if b2 != 0 { parts.append(S99KeyCatalog.hidUsageName(b2)) }
            return parts.joined()
        }
        if isMediaKey {
            let code = UInt16(b1) | (UInt16(b2) << 8)
            return S99KeyCatalog.mediaUsageName(code)
        }
        if isMouseKey {
            switch b1 {
            case 1: return "鼠标左键"
            case 2: return "鼠标右键"
            case 4: return "鼠标中键"
            case 8: return "鼠标后退"
            case 16: return "鼠标前进"
            default: return "鼠标(\(b1))"
            }
        }
        if isPowerKey {
            switch b1 {
            case 1: return "电源"
            case 2: return "唤醒"
            case 4: return "休眠"
            default: return "系统(\(b1))"
            }
        }
        if isRapidFire {
            let countStr = b2 == 0 || b2 == 255 ? "持续" : "\(b2)次"
            return "连发(\(countStr))"
        }
        if isMacro {
            return "宏 #\(Int(b1) + 1)"
        }
        return String(format: "[%02X %02X %02X]", b0, b1, b2)
    }
}

public enum S99KeyLayer: Int, CaseIterable, Identifiable, Codable, Sendable {
    case normal = 0
    case fn = 1

    public var id: Int { rawValue }
    public var title: String {
        switch self {
        case .normal: return "主层"
        case .fn: return "Fn 层"
        }
    }
}

public struct S99KeyDefinition: Identifiable, Hashable, Sendable {
    public let index: Int          // Hardware matrix index 0...127
    public let name: String
    public let code: String
    public let defaultValue: S99KeyTuple
    public let isFnDisable: Bool
    public let left: Double
    public let top: Double
    public let width: Double
    public let height: Double

    public var id: Int { index }

    public init(
        index: Int,
        name: String,
        code: String,
        defaultValue: S99KeyTuple,
        isFnDisable: Bool,
        left: Double,
        top: Double,
        width: Double,
        height: Double
    ) {
        self.index = index
        self.name = name
        self.code = code
        self.defaultValue = defaultValue
        self.isFnDisable = isFnDisable
        self.left = left
        self.top = top
        self.width = width
        self.height = height
    }
}

// MARK: - Macros

public enum S99MacroTriggerMode: Int, CaseIterable, Identifiable, Codable, Sendable {
    case repeatCount = 0
    case toggleLoop = 1
    case holdLoop = 2

    public var id: Int { rawValue }
    public var title: String {
        switch self {
        case .repeatCount: return "按指定次数执行"
        case .toggleLoop: return "再按一次停止循环"
        case .holdLoop: return "按住循环、松开停止"
        }
    }
}

public struct S99MacroEvent: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID = UUID()
    public var isMouse: Bool = false
    public var isKeyDown: Bool = true
    public var hidKeyCode: UInt8         // USB HID Usage ID (keyboard) or mouse mask (1,2,4,8,16)
    public var keyLabel: String
    public var delayMs: UInt16 = 25

    public init(
        id: UUID = UUID(),
        isMouse: Bool = false,
        isKeyDown: Bool = true,
        hidKeyCode: UInt8,
        keyLabel: String,
        delayMs: UInt16 = 25
    ) {
        self.id = id
        self.isMouse = isMouse
        self.isKeyDown = isKeyDown
        self.hidKeyCode = hidKeyCode
        self.keyLabel = keyLabel
        self.delayMs = delayMs
    }
}

public struct S99MacroDefinition: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    public var events: [S99MacroEvent]

    public init(id: UUID = UUID(), name: String, events: [S99MacroEvent] = []) {
        self.id = id
        self.name = name
        self.events = events
    }
}

// MARK: - System-Level macOS Enhancement Models (Works in Bluetooth + 2.4G + USB!)

public struct MacRemapRule: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID = UUID()
    public var enabled: Bool = true
    public var name: String
    public var sourceCGKeyCode: UInt16
    public var targetCGKeyCode: UInt16
    public var bundleIDFilter: String = ""   // Empty = global

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        name: String,
        sourceCGKeyCode: UInt16,
        targetCGKeyCode: UInt16,
        bundleIDFilter: String = ""
    ) {
        self.id = id
        self.enabled = enabled
        self.name = name
        self.sourceCGKeyCode = sourceCGKeyCode
        self.targetCGKeyCode = targetCGKeyCode
        self.bundleIDFilter = bundleIDFilter
    }
}

extension MacRemapRule {
    private static let modifiers: Set<UInt16> = [54, 55, 56, 58, 59, 60, 61, 62]
    private static let capsLock: UInt16 = 57

    /// Caps Lock only reports every other press, which is why it has a setting of its own.
    public static func canStart(from key: UInt16) -> Bool { key != capsLock }
    /// A made-up press of a modifier would not change what other keys do.
    public static func canEnd(in key: UInt16) -> Bool { key != capsLock && !modifiers.contains(key) }
}

public struct MacEnhancementConfig: Codable, Equatable, Sendable {
    public var engineEnabled: Bool = false
    public var swapCommandAndOption: Bool = false
    public var capsLockMode: CapsLockMode = .normal
    public var fRowAsMediaKeys: Bool = false
    public var customRules: [MacRemapRule] = []

    public enum CapsLockMode: String, CaseIterable, Identifiable, Codable, Sendable {
        case normal = "normal"
        case escape = "escape"
        case control = "control"
        case tapEscHoldCtrl = "tapEscHoldCtrl"

        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .normal: return "默认大写锁定"
            case .escape: return "映射为 Escape"
            case .control: return "映射为 Control"
            case .tapEscHoldCtrl: return "轻按 Esc / 长按 Ctrl"
            }
        }
    }

    public init() {}
}

// MARK: - Full Device State & Diagnostics

/// Which parts of the keyboard's memory have been read since it connected.
/// A region that has not been read must never be written back.
public struct S99LoadedRegions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let functionInfo = S99LoadedRegions(rawValue: 1 << 0)
    public static let customLighting = S99LoadedRegions(rawValue: 1 << 1)
    public static let normalLayer = S99LoadedRegions(rawValue: 1 << 2)
    public static let fnLayer = S99LoadedRegions(rawValue: 1 << 3)
    public static let all: S99LoadedRegions = [.functionInfo, .customLighting, .normalLayer, .fnLayer]
}

public struct S99DeviceState: Equatable, Sendable {
    public var loaded: S99LoadedRegions = []
    public var connectionMode: S99ConnectionMode = .disconnected
    public var productName: String = "VGN S99"
    public var firmwareVersion: String = "--"
    public var batteryPercent: Int? = nil
    public var isCharging: Bool = false
    public var isSyncedWithHardware: Bool = false
    public var lighting: S99LightingState = S99LightingState()
    public var lightBar = S99LightBarState()
    public var performance: S99PerformanceState = S99PerformanceState()
    public var normalLayer: [Int: S99KeyTuple] = [:]
    public var fnLayer: [Int: S99KeyTuple] = [:]
    public var rawFunctionBuffer: [UInt8] = Array(repeating: 0, count: 48)
    public var rawNormalKeyBytes: [UInt8] = Array(repeating: 0, count: 384)
    public var rawFnKeyBytes: [UInt8] = Array(repeating: 0, count: 384)
    public var rawCustomLightingBytes: [UInt8] = Array(repeating: 0, count: 384)

    public init() {}

    /// Settings changed on screen that the keyboard has not confirmed yet, by offset.
    public var unsavedSettings: [Int: UInt8] {
        S99Protocol.functionChanges(known: rawFunctionBuffer, lighting: lighting, performance: performance, lightBar: lightBar)
    }

    public func map(of layer: S99KeyLayer) -> [Int: S99KeyTuple] { layer == .normal ? normalLayer : fnLayer }
}

extension S99LoadedRegions {
    public static func layer(_ layer: S99KeyLayer) -> S99LoadedRegions { layer == .normal ? .normalLayer : .fnLayer }
}

public struct HIDLogEntry: Identifiable, Sendable {
    public enum Direction: String, Sendable {
        case tx = "TX"
        case rx = "RX"
        case info = "INFO"
        case error = "ERR"
    }

    public let id: UUID = UUID()
    public let timestamp: Date = Date()
    public let direction: Direction
    public let summary: String
    public let hexPayload: String

    public init(direction: Direction, summary: String, hexPayload: String = "") {
        self.direction = direction
        self.summary = summary
        self.hexPayload = hexPayload
    }
}
