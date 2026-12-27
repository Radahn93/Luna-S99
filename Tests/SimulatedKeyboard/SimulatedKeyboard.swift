import Foundation
import S99Core

/// Answers like an S99 Pro: every answer repeats the command, the length and the address of its request, as seen on the
/// real keyboard over 2.4G and expected by VGN HUB over USB. When the real one keeps what it has been sent is not known;
/// this one does so at once. Nothing here says how likely any of the faults are.
public final class SimulatedKeyboard: S99Transport, @unchecked Sendable {
    public struct Request {
        public let command: UInt8, address: Int, length: Int
        /// How many requests came before this one.
        public let position: Int
    }

    public enum Fault {
        /// Only so many bytes of data arrive.
        case short(Int)
        /// All the data arrive, but the header gives another length.
        case length(UInt8)
        case address(UInt16)
        /// No answer.
        case silence(isStored: Bool)
        case cannotSend
        /// Answers as if all were well and stores nothing.
        case ignores
    }

    public let device: S99DetectedDevice

    private struct Memory {
        var onReport: (([UInt8]) -> Void)?
        var normal = S99LayoutData.defaultNormalBytes, fn = [UInt8](repeating: 0, count: 384), colours = [UInt8](repeating: 0, count: 384)
        var settings = SimulatedKeyboard.settings, macros: [UInt8] = []
        var fault: ((SimulatedKeyboard, Request) -> Fault?)?, afterStoring: ((SimulatedKeyboard, Request) -> Void)?
        var requests: [Request] = []
        var resetErases = true
    }

    // The tests look on from the main thread while requests come in on another. Never held while a test's own code runs.
    private let lock = NSLock()
    private var memory = Memory()
    private subscript<T>(_ path: WritableKeyPath<Memory, T>) -> T {
        get { lock.lock(); defer { lock.unlock() }; return memory[keyPath: path] }
        set { lock.lock(); memory[keyPath: path] = newValue; lock.unlock() }
    }

    public var onReport: (([UInt8]) -> Void)? { get { self[\.onReport] } set { self[\.onReport] = newValue } }
    public var normal: [UInt8] { get { self[\.normal] } set { self[\.normal] = newValue } }
    public var fn: [UInt8] { get { self[\.fn] } set { self[\.fn] = newValue } }
    public var colours: [UInt8] { get { self[\.colours] } set { self[\.colours] = newValue } }
    public var settings: [UInt8] { get { self[\.settings] } set { self[\.settings] = newValue } }
    public private(set) var macros: [UInt8] { get { self[\.macros] } set { self[\.macros] = newValue } }
    public private(set) var requests: [Request] { get { self[\.requests] } set { self[\.requests] = newValue } }
    public var resetErases: Bool { get { self[\.resetErases] } set { self[\.resetErases] = newValue } }
    /// Looked up for every request. May also change the keyboard, or plug in another one, at just that moment.
    public var fault: ((SimulatedKeyboard, Request) -> Fault?)? { get { self[\.fault] } set { self[\.fault] = newValue } }
    /// Called after something has been stored.
    public var afterStoring: ((SimulatedKeyboard, Request) -> Void)? { get { self[\.afterStoring] } set { self[\.afterStoring] = newValue } }

    public init(_ mode: S99ConnectionMode, name: String? = nil, location: Int = 1, id: String = UUID().uuidString) {
        device = S99DetectedDevice(
            id: id, productName: name ?? (mode == .dongle24G ? "VGN S99 2.4G Dongle" : "VGN S99"), vendorID: 0x320F, productID: mode == .dongle24G ? 0x5088 : 0x5055,
            transport: "USB", mode: mode, hasVendorCollection: true, maxInputReportSize: 64, maxOutputReportSize: 64, locationID: location
        )
    }

    /// Read from an S99 Pro with firmware 1.14.
    public static let settings: [UInt8] = [
        0x00, 0x03, 0x04, 0x02, 0x00, 0x00, 0x7F, 0x00, 0x7F, 0x00, 0x00, 0x00, 0x00, 0xB4, 0x00, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x04, 0x02, 0x01, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    ]

    public static let writeCommands: Set<UInt8> = [6, 9, 11, 13, 21, 39]
    public var writes: [Request] { requests.filter { Self.writeCommands.contains($0.command) } }
    public func forgetRequests() { requests = [] }

    public func key(_ index: Int, on layer: S99KeyLayer = .normal) -> S99KeyTuple {
        S99Protocol.decodeKeymap(bytes: layer == .normal ? normal : fn)[index]!
    }

    public func setKey(_ index: Int, _ value: S99KeyTuple, on layer: S99KeyLayer = .normal) {
        if layer == .normal { normal = S99Protocol.applyKeyUpdate(baseBytes: normal, keyIndex: index, value: value) }
        else { fn = S99Protocol.applyKeyUpdate(baseBytes: fn, keyIndex: index, value: value) }
    }

    /// The keys that differ from an earlier state of the main layer.
    public func changedKeys(since before: [UInt8]) -> [Int] {
        let old = S99Protocol.decodeKeymap(bytes: before), new = S99Protocol.decodeKeymap(bytes: normal)
        return old.keys.filter { old[$0] != new[$0] }.sorted()
    }

    public func colour(_ index: Int) -> S99RGBColor { S99Protocol.decodeCustomLighting(bytes: colours)[index]! }

    public func send(_ report: [UInt8]) throws {
        let request = Request(command: report[3], address: Int(report[5]) | Int(report[6]) << 8, length: Int(report[4]), position: requests.count)
        requests.append(request)
        let fault = fault?(self, request)
        if case .cannotSend? = fault { throw S99HIDError.sendFailed(-536870212) }

        var isStored = true, answers = ![1, 2, 13].contains(request.command)
        switch fault {
        case .silence(let stored)?: isStored = stored; answers = false
        case .ignores?: isStored = false
        default: break
        }
        var data = Array(report[8..<8 + min(56, request.length)])
        switch request.command {
        case 3: data = [UInt8](repeating: 0, count: 24); if request.address == 24 { data[4] = 0x14; data[5] = 0x01 }
        case 26: data = [80, 0, 0, 0, 0, 0]
        case 5: data = Array(settings[request.address..<request.address + request.length])
        case 8: data = Array(normal[request.address..<request.address + request.length])
        case 38: data = Array(fn[request.address..<request.address + request.length])
        case 10: data = Array(colours[request.address..<request.address + request.length])
        case 6: if isStored { settings.replaceSubrange(request.address..<request.address + data.count, with: data) }
        case 9: if isStored { normal.replaceSubrange(request.address..<request.address + data.count, with: data) }
        case 39: if isStored { fn.replaceSubrange(request.address..<request.address + data.count, with: data) }
        case 11: if isStored { colours.replaceSubrange(request.address..<request.address + data.count, with: data) }
        case 21: if isStored { macros = Array(macros.prefix(request.address)) + data }
        case 13:
            if isStored, resetErases {
                normal = S99LayoutData.defaultNormalBytes
                fn = [UInt8](repeating: 0, count: 384)
                settings = Self.settings
            }
        default: break
        }
        if isStored, Self.writeCommands.contains(request.command) { afterStoring?(self, request) }
        guard answers else { return }

        var answer: [UInt8] = [4, 0, 0, request.command, UInt8(request.length), report[5], report[6], 0] + data
        answer += [UInt8](repeating: 0, count: 64 - answer.count)
        switch fault {
        case .short(let count)?: answer = Array(answer.prefix(8 + count))
        case .length(let length)?: answer[4] = length
        case .address(let address)?: answer[5] = UInt8(address & 0xFF); answer[6] = UInt8(address >> 8)
        default: break
        }
        onReport?(answer)
    }
}
