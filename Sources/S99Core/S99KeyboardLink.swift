import Foundation

/// Reads and writes the keyboard. Every operation names the session it belongs to and runs from beginning to end
/// without another one in between, also where it reads, writes and reads again.
public final class S99KeyboardLink: @unchecked Sendable {
    public var onLog: ((HIDLogEntry) -> Void)?
    public let timing: S99Timing

    private let queue = DispatchQueue(label: "com.s99studio.hid.io", qos: .userInitiated)
    private let lock = NSLock()
    private var session: S99Session?
    private var opened: UInt64 = 0

    public init(timing: S99Timing = S99Timing()) { self.timing = timing }

    // MARK: - Connection

    /// Takes an opened interface into use, in place of the one before.
    @discardableResult
    public func open(_ transport: S99Transport) -> S99SessionID {
        lock.lock()
        let old = session
        opened += 1
        let new = S99Session(id: S99SessionID(number: opened), transport: transport, timing: timing) { [weak self] in self?.onLog?($0) }
        session = new
        lock.unlock()
        old?.end()
        return new.id
    }

    public func close() {
        lock.lock()
        let old = session
        session = nil
        lock.unlock()
        old?.end()
    }

    public var current: S99SessionID? {
        lock.lock()
        defer { lock.unlock() }
        return session?.id
    }

    private func perform<T>(on id: S99SessionID, _ body: @escaping (S99Session) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                lock.lock()
                let session = session
                lock.unlock()
                continuation.resume(with: Result {
                    guard let session, session.id == id else { throw S99HIDError.deviceChanged }
                    return try body(session)
                })
            }
        }
    }

    // MARK: - Reading

    public func readBattery(on id: S99SessionID) async throws -> (percent: Int, isCharging: Bool) {
        try await perform(on: id) { session in
            guard let battery = S99Protocol.parseBattery(payload: try session.data(for: S99Protocol.getBatteryRequest())) else {
                throw S99HIDError.incompleteAnswer("电量")
            }
            return battery
        }
    }

    public func readFirmwareVersion(on id: S99SessionID) async throws -> String {
        try await perform(on: id) { session in
            let requests = S99Protocol.getVersionRequests()
            _ = try session.data(for: requests[0])
            session.timing.pause(0.02)
            return S99Protocol.parseFirmwareVersion(secondChunkPayload: try session.data(for: requests[1]))
        }
    }

    public func readSettings(on id: S99SessionID, quietly: Bool = false) async throws -> [UInt8] {
        try await perform(on: id) { try $0.readSettings(quietly: quietly) }
    }

    public func readMatrix(_ region: S99MatrixRegion, on id: S99SessionID) async throws -> [UInt8] {
        try await perform(on: id) { try $0.readMatrix(region) }
    }

    // MARK: - Settings and colours

    /// Changes single bytes of the settings, on top of what the keyboard holds at this moment.
    /// - Parameter change: gets the keyboard's present settings and returns the bytes to change, by offset
    /// - Throws: `S99WriteInterrupted` if it broke off after something had been sent
    public func updateSettings(on id: S99SessionID, _ change: @escaping @Sendable ([UInt8]) -> [Int: UInt8]) async throws -> S99SettingsUpdate {
        try await perform(on: id) { session in
            let before = try session.readSettings()
            let changes = change(before).filter { before.indices.contains($0.key) && before[$0.key] != $0.value }
            guard !changes.isEmpty else { return S99SettingsUpdate(before: before, after: before, changes: [:]) }
            var wanted = before
            for (offset, byte) in changes { wanted[offset] = byte }
            do {
                try session.writeSettings(wanted)
            } catch {
                throw S99WriteInterrupted(reason: error, actual: try? session.readSettings())
            }
            var after: [UInt8]
            do {
                after = try session.readSettings()
                // Over 2.4G the real keyboard reported the new value at once. Should it ever take longer, it gets about a second.
                for pause in [0.06, 0.12, 0.25, 0.5] where changes.contains(where: { after[$0.key] != $0.value }) {
                    session.timing.pause(pause)
                    after = try session.readSettings()
                }
            } catch {
                throw S99WriteInterrupted(reason: error, actual: nil)
            }
            return S99SettingsUpdate(before: before, after: after, changes: changes)
        }
    }

    /// Paints some keys and leaves the colours of all others as they are in the keyboard now.
    /// - Throws: `S99WriteInterrupted` if it broke off after something had been sent
    public func updateColours(on id: S99SessionID, _ colours: [Int: S99RGBColor]) async throws -> S99ColourUpdate {
        try await perform(on: id) { session in
            let before = try session.readMatrix(.customLighting)
            let wanted = colours.reduce(before) { S99Protocol.applyCustomKeyColor(baseBytes: $0, keyIndex: $1.key, color: $1.value) }
            guard wanted != before else { return S99ColourUpdate(after: before, difference: S99MatrixDifference()) }
            let (after, difference) = try session.replaceMatrix(.customLighting, before: before, with: wanted, edited: Set(colours.keys))
            return S99ColourUpdate(after: after, difference: difference)
        }
    }

    // MARK: - Keys and macros

    /// Writes key changes, and the macros they play if there are any, as one operation: read both layers, check, back up,
    /// send, read again, compare. It stops at the first thing that is not as it should be.
    /// - Parameter approve: gets both layers as they are now, before anything is sent. Throwing there leaves the keyboard untouched.
    /// - Throws: only as long as nothing has been sent. Afterwards the report says what happened.
    public func writeKeys(
        on id: S99SessionID, _ write: S99KeyWrite, approve: @escaping (_ before: [S99KeyLayer: [UInt8]]) throws -> Void
    ) async throws -> S99KeyWriteReport {
        try await perform(on: id) { session in
            var before: [S99KeyLayer: [UInt8]] = [:]
            for layer in S99KeyLayer.allCases { before[layer] = try session.readMatrix(layer.region) }
            let wanted = try write.applied(to: before)
            let packets = try write.macros.map { try S99Protocol.buildMacroWriteRequests(macros: $0, isDongle: session.isDongle) } ?? []
            try approve(before)

            var report = S99KeyWriteReport(before: before)
            if !packets.isEmpty {
                do {
                    for packet in packets {
                        try session.exchange(packet, as: .write)
                        if session.isDongle { session.timing.pause(0.025) }
                    }
                    report.macros = .sent
                } catch {
                    report.macros = .interrupted(error.localizedDescription)
                    return report
                }
            }
            for layer in S99KeyLayer.allCases {
                guard let old = before[layer], let new = wanted[layer], new != old else {
                    report.layers[layer] = .init(outcome: .unchanged, bytes: before[layer])
                    continue
                }
                do {
                    let (after, difference) = try session.replaceMatrix(layer.region, before: old, with: new, edited: Set((write.keys[layer] ?? [:]).keys))
                    report.layers[layer] = .init(outcome: difference.isEmpty ? .confirmed : .differs(difference), bytes: after)
                    if !difference.isEmpty { return report }
                } catch let stop as S99WriteInterrupted {
                    report.layers[layer] = .init(outcome: .interrupted(stop.reason.localizedDescription), bytes: stop.actual)
                    return report
                }
            }
            return report
        }
    }

    /// Asks the keyboard to erase itself. It does not say whether it did; only reading it afterwards can show that.
    public func factoryReset(on id: S99SessionID) async throws {
        try await perform(on: id) { session in
            try session.exchange(S99Protocol.restoreFactoryRequest(), as: .unanswered)
            // VGN HUB waits as long before it reads again.
            session.timing.pause(2)
        }
    }

    // MARK: - Diagnostics

    /// Sends a read typed in by hand. Anything that would change the keyboard is turned down.
    public func diagnosticRead(on id: S99SessionID, hex: String) async throws -> String {
        let request = try S99Protocol.diagnosticRequest(hex: hex)
        return try await perform(on: id) { session in
            guard let answer = try session.exchange(request, as: .read, attempts: 1) else { throw S99HIDError.responseTimeout("cmd=\(request[3])") }
            let data = answer.payload.prefix(Int(answer.length)).map { String(format: "%02X", $0) }.joined(separator: " ")
            return "cmd=\(answer.command) len=\(answer.length) addr=\(answer.address) data=" + data
        }
    }
}

extension S99Session {
    /// Writes a whole table and compares what the keyboard holds afterwards, every transferred byte of it.
    fileprivate func replaceMatrix(_ region: S99MatrixRegion, before: [UInt8], with wanted: [UInt8], edited: Set<Int>) throws -> ([UInt8], S99MatrixDifference) {
        do {
            try writeMatrix(region, wanted)
        } catch {
            throw S99WriteInterrupted(reason: error, actual: try? readMatrix(region))
        }
        do {
            let covered = S99Protocol.matrixBytesTransferred(isDongle: isDongle)
            var after = try readMatrix(region)
            var difference = S99MatrixDifference(region, wanted: wanted, found: after, edited: edited, covered: covered)
            for pause in [0.15, 0.6] where !difference.isEmpty {
                timing.pause(pause)
                after = try readMatrix(region)
                difference = S99MatrixDifference(region, wanted: wanted, found: after, edited: edited, covered: covered)
            }
            return (after, difference)
        } catch {
            throw S99WriteInterrupted(reason: error, actual: nil)
        }
    }
}

// MARK: - What is written, and what became of it

/// Writing broke off after something had been sent.
public struct S99WriteInterrupted: LocalizedError {
    public let reason: Error
    /// What the keyboard holds now, if it could still be asked.
    public let actual: [UInt8]?
    public var errorDescription: String? { reason.localizedDescription }
}

public struct S99SettingsUpdate: Sendable {
    public let before: [UInt8]
    public let after: [UInt8]
    /// The bytes that were sent because they differed.
    public let changes: [Int: UInt8]
    public var isConfirmed: Bool { changes.allSatisfy { after[$0.key] == $0.value } }
}

public struct S99ColourUpdate: Sendable {
    public let after: [UInt8]
    public let difference: S99MatrixDifference
}

/// Where a table read back differs from the one that was sent.
public struct S99MatrixDifference: Equatable, Sendable {
    /// Edited slots that do not hold what they should.
    public var missed: [Int] = []
    /// Slots nobody edited that changed all the same.
    public var disturbed: [Int] = []

    public var isEmpty: Bool { missed.isEmpty && disturbed.isEmpty }

    public init() {}

    init(_ region: S99MatrixRegion, wanted: [UInt8], found: [UInt8], edited: Set<Int>, covered: Int) {
        for slot in 0..<covered / 3 {
            let bytes = slot * 3..<slot * 3 + 3
            var (a, b) = (S99KeyTuple(bytes: Array(wanted[bytes])), S99KeyTuple(bytes: Array(found[bytes])))
            // Two ways to say the same thing about a key; about a colour they would be two colours.
            if region != .customLighting { (a, b) = (a.normalized, b.normalized) }
            guard a != b else { continue }
            if edited.contains(slot) { missed.append(slot) } else { disturbed.append(slot) }
        }
    }
}

/// Key changes to be written together, frozen at the moment they were asked for.
public struct S99KeyWrite: Equatable, Sendable {
    public var keys: [S99KeyLayer: [Int: S99KeyTuple]]
    /// Replaces every macro in the keyboard. Nil leaves them alone, and then no key may be given a macro either.
    public var macros: [S99MacroDefinition]?

    public init(keys: [S99KeyLayer: [Int: S99KeyTuple]], macros: [S99MacroDefinition]? = nil) {
        self.keys = keys
        self.macros = macros
    }

    /// Both layers as they should be afterwards.
    public func applied(to before: [S99KeyLayer: [UInt8]]) throws -> [S99KeyLayer: [UInt8]] {
        if keys.values.contains(where: { $0.values.contains(where: \.isMacro) }), macros == nil { throw S99KeyWriteError.macroWithoutTable }
        var after: [S99KeyLayer: [UInt8]] = [:]
        for (layer, bytes) in before {
            guard (keys[layer] ?? [:]).keys.allSatisfy({ S99LayoutData.byIndex[$0] != nil }) else { throw S99KeyWriteError.noSuchKey }
            after[layer] = (keys[layer] ?? [:]).reduce(bytes) { S99Protocol.applyKeyUpdate(baseBytes: $0, keyIndex: $1.key, value: $1.value) }
        }
        func playable(_ bytes: [UInt8]) -> [S99KeyTuple] {
            let map = S99Protocol.decodeKeymap(bytes: bytes)
            return S99LayoutData.keys.compactMap { map[$0.index] }
        }
        if let macros, after.values.contains(where: { playable($0).contains { ($0.macroTrigger?.index ?? -1) >= macros.count } }) { throw S99KeyWriteError.macroMissing }
        if let old = before[.normal], let new = after[.normal], playable(old).contains(.fnKey), !playable(new).contains(.fnKey) { throw S99KeyWriteError.losesFn }
        return after
    }
}

public enum S99KeyWriteError: LocalizedError, Equatable {
    case losesFn, macroWithoutTable, macroMissing, noSuchKey, keymapChanged
    case notBackedUp(String)

    public var errorDescription: String? {
        switch self {
        case .losesFn: return "主层至少要留一个 Fn 键，否则键盘自带的 Fn 功能都用不了。这次没有写入"
        case .macroWithoutTable: return "宏触发键要在「宏」页和宏一起写入。这次没有写入"
        case .macroMissing: return "有按键绑着列表里没有的宏。这次没有写入，请重新同步后再试"
        case .noSuchKey: return "待写入的改动里有键盘上不存在的键。这次没有写入"
        case .keymapChanged: return "键盘里的宏触发键和确认时看到的不一样了。这次没有写入，请重新同步后再确认一次"
        case .notBackedUp(let reason): return "没能先备份现在的键位（\(reason)），所以没有写入"
        }
    }
}

public struct S99KeyWriteReport: Sendable {
    public enum Outcome: Equatable, Sendable {
        /// Never got to it.
        case notStarted
        /// The keyboard held these values already.
        case unchanged
        case confirmed
        /// Written, but what came back is not what was sent.
        case differs(S99MatrixDifference)
        /// Broke off part way, for the reason given.
        case interrupted(String)
    }

    public enum Macros: Equatable, Sendable {
        case notAsked
        /// The keyboard has no command to read macros, so this is all that can be said.
        case sent
        case interrupted(String)
    }

    public struct Layer: Sendable {
        public var outcome: Outcome
        /// What the keyboard holds now; nil if that is not known.
        public var bytes: [UInt8]?
    }

    public let before: [S99KeyLayer: [UInt8]]
    public var macros = Macros.notAsked
    public var layers: [S99KeyLayer: Layer]

    init(before: [S99KeyLayer: [UInt8]]) {
        self.before = before
        layers = before.mapValues { Layer(outcome: .notStarted, bytes: $0) }
    }

    /// Everything asked for is in the keyboard, and nothing else has changed.
    public var isComplete: Bool {
        if case .interrupted = macros { return false }
        return layers.values.allSatisfy { $0.outcome == .unchanged || $0.outcome == .confirmed }
    }
}
