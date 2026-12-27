import Foundation

public struct S99StudioPersistedData: Codable, Equatable, Sendable {
    public var macros: [S99MacroDefinition] = [
        S99MacroDefinition(
            name: "快速复制粘贴",
            events: [
                S99MacroEvent(isKeyDown: true, hidKeyCode: 227, keyLabel: "L-Win/Cmd", delayMs: 15),
                S99MacroEvent(isKeyDown: true, hidKeyCode: 6, keyLabel: "C", delayMs: 20),
                S99MacroEvent(isKeyDown: false, hidKeyCode: 6, keyLabel: "C", delayMs: 15),
                S99MacroEvent(isKeyDown: false, hidKeyCode: 227, keyLabel: "L-Win/Cmd", delayMs: 40),
                S99MacroEvent(isKeyDown: true, hidKeyCode: 227, keyLabel: "L-Win/Cmd", delayMs: 15),
                S99MacroEvent(isKeyDown: true, hidKeyCode: 25, keyLabel: "V", delayMs: 20),
                S99MacroEvent(isKeyDown: false, hidKeyCode: 25, keyLabel: "V", delayMs: 15),
                S99MacroEvent(isKeyDown: false, hidKeyCode: 227, keyLabel: "L-Win/Cmd", delayMs: 10)
            ]
        )
    ]
    public var macEnhancement: MacEnhancementConfig = MacEnhancementConfig()
    public var pollBatteryIntervalSeconds: Int = 30
    public var lowBatteryAlertThreshold: Int = 20
    public var showBatteryPercentInMenuBar: Bool = true
    /// Optional so that settings saved by earlier versions still decode.
    public var keymapDraft: S99KeymapDraft?
    /// Nil means follow the system.
    public var appearance: S99Appearance?
    /// macOS has no Num Lock, so the app remembers whether its lamp was on.
    public var numLockLight: Bool?
    /// The light bar's brightness before it was switched off here.
    public var lightBarBrightness: Int?
    /// Whether the light bar should signal a cable connection, which the keyboard itself does not.
    public var signalsCable: Bool?
    /// The bar's settings to put back if the app was closed while signalling.
    public var lightBarBeforeSignal: S99LightBarState?
    /// Height of the keyboard picture above its panel, as a share of the page. Nil for the usual one.
    public var boardShare: Double?
    /// Whether the macro page shows steps of equal width instead of real time.
    public var macroShowsSteps: Bool?

    public init() {}
}

public final class ProfileStore {
    public let fileURL: URL

    public init(directory: URL? = nil) {
        let baseDir: URL
        if let dir = directory {
            baseDir = dir
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            baseDir = appSupport.appendingPathComponent("S99Studio", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        self.fileURL = baseDir.appendingPathComponent("config.json")
    }

    public func load() -> S99StudioPersistedData {
        guard let data = try? Data(contentsOf: fileURL) else { return S99StudioPersistedData() }
        if let decoded = try? JSONDecoder().decode(S99StudioPersistedData.self, from: data) { return decoded }
        // Keep an unreadable file: the next save would otherwise replace the user's macros with defaults.
        let kept = fileURL.deletingPathExtension().appendingPathExtension("unreadable-\(Self.stamp()).json")
        try? FileManager.default.copyItem(at: fileURL, to: kept)
        return S99StudioPersistedData()
    }

    public func save(_ data: S99StudioPersistedData) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(data).write(to: fileURL, options: .atomic)
    }

    // MARK: - Keymap backups

    private var backupDirectory: URL { fileURL.deletingLastPathComponent().appendingPathComponent("KeymapBackups", isDirectory: true) }

    /// Saves the key matrices exactly as the keyboard reported them, unless the newest backup already matches.
    /// - Throws: unless the backup can be read again from the disk
    public func backUpKeymap(_ backup: S99KeymapBackup) throws {
        if let latest = keymapBackups().first, latest.normal == backup.normal, latest.fn == backup.fn { return }
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        // The time alone would not do: two backups within one second must not replace each other.
        let name = "keymap-\(Self.stamp(backup.date))-\(UUID().uuidString.prefix(8)).json"
        let url = backupDirectory.appendingPathComponent(name)
        try JSONEncoder().encode(backup).write(to: url, options: .atomic)
        let stored = try JSONDecoder().decode(S99KeymapBackup.self, from: Data(contentsOf: url))
        guard stored.normal == backup.normal, stored.fn == backup.fn else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Newest first.
    public func keymapBackups() -> [S99KeymapBackup] {
        let files = (try? FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(S99KeymapBackup.self, from: Data(contentsOf: $0)) }
            .sorted { $0.date > $1.date }
    }

    private static func stamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}

public struct S99KeymapBackup: Codable, Equatable, Identifiable, Sendable {
    public let date: Date
    public let normal: [UInt8]
    public let fn: [UInt8]
    // Missing in older backups.
    public var product: String?
    public var connection: S99ConnectionMode?
    public var firmware: String?
    /// How many bytes of each table came from the keyboard; the rest is only filled up with zeros.
    public var bytesRead: Int?
    public var id: Date { date }

    public init(date: Date = Date(), normal: [UInt8], fn: [UInt8], product: String? = nil, connection: S99ConnectionMode? = nil, firmware: String? = nil) {
        self.date = date
        self.normal = normal
        self.fn = fn
        self.product = product
        self.connection = connection
        self.firmware = firmware
        bytesRead = connection.map { S99Protocol.matrixBytesTransferred(isDongle: $0 == .dongle24G) }
    }
}
