import Foundation
import IOKit

/// One control interface that has been opened. Whether it is a real keyboard or a simulated one in the tests makes
/// no difference to what lies above.
public protocol S99Transport: AnyObject {
    var device: S99DetectedDevice { get }
    /// Every report from the keyboard, on any thread.
    var onReport: (([UInt8]) -> Void)? { get set }
    func send(_ report: [UInt8]) throws
}

/// Names one opening of one control interface. The same keyboard plugged in again gets another one.
public struct S99SessionID: Hashable, Sendable {
    let number: UInt64
}

/// How long to wait. The tests use shorter times.
public struct S99Timing: Sendable {
    /// Seconds until a request counts as unanswered.
    public var answer: Double
    /// Factor for the pauses the keyboard needs between packets.
    public var pace: Double

    public init(answer: Double = 0.45, pace: Double = 1) {
        self.answer = answer
        self.pace = pace
    }

    func pause(_ seconds: Double) { if pace > 0 { Thread.sleep(forTimeInterval: seconds * pace) } }
    public func sleep(_ seconds: Double) async { if pace > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * pace * 1_000_000_000)) } }
}

/// Requests and answers on one opened interface. Once it is over, for whatever reason, nothing more is sent: a
/// transfer begun with one keyboard can never go on with another.
final class S99Session: @unchecked Sendable {
    enum Kind {
        /// The answer must hold exactly the range asked for.
        case read
        /// The answer must name the command and the address. What was stored is checked by reading it back.
        case write
        /// No answer comes.
        case unanswered
    }

    private final class Waiting {
        let command: UInt8, address: UInt16, length: UInt8, kind: Kind, isQuiet: Bool
        let arrived = DispatchSemaphore(value: 0)
        var answer: Result<S99Protocol.ParsedResponse, Error>?

        init(_ request: [UInt8], _ kind: Kind, isQuiet: Bool) {
            command = request[3]
            length = request[4]
            address = UInt16(request[5]) | (UInt16(request[6]) << 8)
            self.kind = kind
            self.isQuiet = isQuiet
        }
    }

    let id: S99SessionID
    let transport: S99Transport
    let timing: S99Timing
    private let log: (HIDLogEntry) -> Void
    private let lock = NSLock()
    private var isOver = false
    private var waiting: Waiting?

    var isDongle: Bool { transport.device.mode == .dongle24G }

    init(id: S99SessionID, transport: S99Transport, timing: S99Timing, log: @escaping (HIDLogEntry) -> Void) {
        self.id = id
        self.transport = transport
        self.timing = timing
        self.log = log
        transport.onReport = { [weak self] in self?.receive($0) }
    }

    /// The keyboard is gone. Whoever is waiting for an answer learns it at once.
    func end() {
        lock.lock()
        isOver = true
        let left = waiting
        waiting = nil
        left?.answer = .failure(S99HIDError.deviceChanged)
        lock.unlock()
        transport.onReport = nil
        left?.arrived.signal()
    }

    private var hasEnded: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isOver
    }

    private func receive(_ report: [UInt8]) {
        guard let answer = S99Protocol.ParsedResponse(rawReport: report) else { return }
        lock.lock()
        let mine = waiting.flatMap { $0.command == answer.command && $0.address == answer.address ? $0 : nil }
        if let mine {
            let isWhole = answer.length == mine.length && answer.payload.count >= Int(mine.length)
            mine.answer = mine.kind == .read && !isWhole ? .failure(S99HIDError.incompleteAnswer("cmd=\(mine.command) addr=\(mine.address)")) : .success(answer)
            waiting = nil
        }
        lock.unlock()
        if mine?.isQuiet != true {
            log(HIDLogEntry(direction: .rx, summary: "cmd=\(answer.command) len=\(answer.length) addr=\(answer.address)", hexPayload: Self.shown(report)))
        }
        mine?.arrived.signal()
    }

    /// Sends one report and waits for the answer that belongs to it. Asking again is harmless: a read changes nothing,
    /// and a write puts the same bytes in the same place.
    @discardableResult
    func exchange(_ request: [UInt8], as kind: Kind, attempts: Int = 3, quietly: Bool = false) throws -> S99Protocol.ParsedResponse? {
        var problem: Error = S99HIDError.responseTimeout("cmd=\(request[3])")
        for attempt in 1...max(1, kind == .unanswered ? 1 : attempts) {
            let waiter = Waiting(request, kind, isQuiet: quietly)
            lock.lock()
            if isOver { lock.unlock(); throw S99HIDError.deviceChanged }
            waiting = kind == .unanswered ? nil : waiter
            lock.unlock()

            if !quietly {
                log(HIDLogEntry(
                    direction: .tx, summary: "cmd=\(waiter.command) len=\(waiter.length) addr=\(waiter.address)" + (attempt > 1 ? " (重试 \(attempt))" : ""),
                    hexPayload: Self.shown(request)
                ))
            }
            do {
                try transport.send(request)
            } catch {
                stopWaiting(for: waiter)
                if hasEnded { throw S99HIDError.deviceChanged }
                if error as? S99HIDError == .inputMonitoringDenied { throw error }
                problem = error
                timing.pause(0.025)
                continue
            }
            if kind == .unanswered {
                timing.pause(0.015)
                return nil
            }
            let result = waiter.arrived.wait(timeout: .now() + timing.answer)
            stopWaiting(for: waiter)
            lock.lock()
            let answer = waiter.answer
            lock.unlock()
            switch answer {
            case .success(let answer)? where result == .success: return answer
            case .failure(let error)?:
                if error as? S99HIDError == .deviceChanged { throw error }
                problem = error
            default: problem = S99HIDError.responseTimeout("cmd=\(waiter.command) addr=\(waiter.address)")
            }
            timing.pause(0.03)
        }
        throw problem
    }

    private func stopWaiting(for waiter: Waiting) {
        lock.lock()
        if waiting === waiter { waiting = nil }
        lock.unlock()
    }

    /// What the log shows of a report. Macros may spell out what somebody types, so their steps stay out of it.
    static func shown(_ report: [UInt8]) -> String {
        let isMacro = report.count > 8 && report[3] == S99Protocol.Command.setMacro.rawValue
        let hex = report.prefix(isMacro ? 8 : 32).map { String(format: "%02X", $0) }.joined(separator: " ")
        return isMacro ? hex + " （宏内容不显示）" : hex
    }
}

// MARK: - Whole regions

extension S99Session {
    private func isControl(_ request: [UInt8]) -> Bool {
        request[3] == S99Protocol.Command.quickStart.rawValue || request[3] == S99Protocol.Command.quickEnd.rawValue
    }

    /// The 48 bytes of settings, both halves whole.
    func readSettings(quietly: Bool = false) throws -> [UInt8] {
        var bytes: [UInt8] = []
        for request in S99Protocol.getFunctionInfoRequests() {
            if !bytes.isEmpty, isDongle { timing.pause(0.02) }
            bytes += try data(for: request, quietly: quietly)
        }
        return bytes
    }

    func writeSettings(_ bytes: [UInt8]) throws {
        for request in S99Protocol.setFunctionInfoRequests(buffer: bytes) {
            try exchange(request, as: .write)
            timing.pause(0.025)
        }
    }

    /// A table of three bytes per key slot. Over 2.4G the last 24 of its 384 bytes, which belong to no key, are never
    /// transferred and stay zero.
    func readMatrix(_ region: S99MatrixRegion) throws -> [UInt8] {
        var bytes: [UInt8] = []
        for request in S99Protocol.buildBlockReadRequests(command: region.readCommand, isDongle: isDongle) {
            if isControl(request) { try exchange(request, as: .unanswered); continue }
            bytes += try data(for: request)
            if isDongle { timing.pause(0.02) }
        }
        guard bytes.count == S99Protocol.matrixBytesTransferred(isDongle: isDongle) else { throw S99HIDError.incompleteAnswer("\(region)") }
        return bytes + [UInt8](repeating: 0, count: S99Protocol.matrixByteCount - bytes.count)
    }

    func writeMatrix(_ region: S99MatrixRegion, _ bytes: [UInt8]) throws {
        for request in S99Protocol.buildBlockWriteRequests(command: region.writeCommand, data: bytes, isDongle: isDongle) {
            if isControl(request) { try exchange(request, as: .unanswered); continue }
            try exchange(request, as: .write)
            if isDongle { timing.pause(region == .customLighting ? 0.06 : 0.025) }
        }
    }

    /// Exactly the bytes a read asked for.
    func data(for request: [UInt8], quietly: Bool = false) throws -> [UInt8] {
        guard let answer = try exchange(request, as: .read, quietly: quietly) else { throw S99HIDError.incompleteAnswer("cmd=\(request[3])") }
        return Array(answer.payload.prefix(Int(request[4])))
    }
}

/// The tables with one entry of three bytes for each key slot.
public enum S99MatrixRegion: Sendable {
    case normalLayer, fnLayer, customLighting

    var readCommand: S99Protocol.Command {
        switch self {
        case .normalLayer: return .readKey
        case .fnLayer: return .fnReadKey
        case .customLighting: return .getCustomLightEffect
        }
    }

    var writeCommand: S99Protocol.Command {
        switch self {
        case .normalLayer: return .changeKeys
        case .fnLayer: return .fnChangeKeys
        case .customLighting: return .setCustomLightEffect
        }
    }
}

extension S99KeyLayer {
    var region: S99MatrixRegion { self == .normal ? .normalLayer : .fnLayer }
}
