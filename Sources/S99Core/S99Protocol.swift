import Foundation

/// Byte-accurate implementation of the official VGN S99 (Weisheng / Evision) HID protocol.
/// Reverse-engineered via REA static analysis of VGN Web HUB (drive.vgnlab.com.cn, class Yc)
/// and verified against the physical VGN S99 2.4G Dongle HID Report Descriptor (0xFF1C:0x0092, Report ID 0x04).
public enum S99Protocol {
    // MARK: - USB / HID Identifiers

    public static let vendorID: Int = 0x320F          // 12815 (Evision / Shenzhen Weisheng / Telink)
    public static let wiredProductID: Int = 0x5055    // 20565 (VGN S99 USB Wired & BLE)
    public static let dongleProductID: Int = 0x5088   // 20616 (VGN S99 2.4G Dongle)
    public static let vendorUsagePage: Int = 0xFF1C   // 65308
    public static let vendorUsage: Int = 0x0092       // 146
    public static let reportID: UInt8 = 0x04
    public static let reportLengthWithID: Int = 64    // Report ID (1 byte) + 63 payload bytes (Report Count = 0x3F)
    public static let payloadLength: Int = 63

    public static let matrixKeySlotCount: Int = 128
    public static let matrixByteCount: Int = 384      // 128 slots * 3 bytes
    public static let functionInfoByteCount: Int = 48 // 2 * 24 bytes

    // MARK: - Weisheng Command Codes (pc)

    public enum Command: UInt8, Sendable {
        case quickStart = 1              // QuickCommunicationStarts
        case quickEnd = 2                // QuickCommunicationEnd
        case getVersion = 3              // GetVersion
        case getFunctionInfo = 5         // GetFunctionInformation
        case setFunctionInfo = 6         // SetFunctionInformation
        case readKey = 8                 // ReadKey (Layer 0)
        case changeKeys = 9              // ChangeKeys (Layer 0)
        case getCustomLightEffect = 10   // GetCustomLightEffect
        case setCustomLightEffect = 11   // SetCustomLightEffect
        case restoreFactory = 13         // RestoreFactorySettings
        case setMacro = 21               // SetMacro (0x15)
        case getBatteryLevel = 26        // GetBatterLevel (0x1A)
        case getLightEffectMatrix = 27   // GetLightEffectMatrix
        case fnReadKey = 38              // FnReadKey (Layer 1)
        case fnChangeKeys = 39           // FnChangeKeys (Layer 1)

        /// Whether it only asks and leaves the keyboard as it is.
        var isRead: Bool {
            switch self {
            case .getVersion, .getFunctionInfo, .readKey, .getCustomLightEffect, .getBatteryLevel, .getLightEffectMatrix, .fnReadKey: return true
            default: return false
            }
        }
    }


    // MARK: - Low-Level Packet Framing

    /// Builds a 64-byte HID Output Report starting with Report ID 0x04.
    /// Wire layout (after byte 0 Report ID):
    ///   [1]=0, [2]=0, [3]=cmd, [4]=length, [5]=addrLo, [6]=addrHi, [7]=0, [8...]=data
    public static func buildReport(
        command: Command,
        length: UInt8 = 0,
        address: UInt16 = 0,
        data: [UInt8] = []
    ) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: reportLengthWithID)
        packet[0] = reportID
        packet[1] = 0x00
        packet[2] = 0x00
        packet[3] = command.rawValue
        packet[4] = length
        packet[5] = UInt8(address & 0xFF)
        packet[6] = UInt8((address >> 8) & 0xFF)
        packet[7] = 0x00

        let maxCopy = min(data.count, reportLengthWithID - 8)
        if maxCopy > 0 {
            for i in 0..<maxCopy {
                packet[8 + i] = data[i]
            }
        }
        return packet
    }

    /// Normalizes an incoming HID input report into a 63-byte body (without leading Report ID 0x04).
    /// Handles both macOS IOHIDDevice reports (leading 0x04) and stripped 63-byte bodies.
    public static func stripReportID(_ raw: [UInt8]) -> [UInt8]? {
        if raw.count == reportLengthWithID && raw[0] == reportID {
            return Array(raw.dropFirst())
        }
        if raw.count >= 7 && raw[0] == reportID && raw.count > 7 && raw[3] != 0 && raw[2] == 0 {
            return Array(raw.dropFirst())
        }
        if raw.count >= 7 {
            return raw
        }
        return nil
    }

    /// Parsed header + payload from an incoming Weisheng report body (63 bytes, no Report ID).
    public struct ParsedResponse: Equatable, Sendable {
        public let command: UInt8
        public let length: UInt8
        public let address: UInt16
        public let payload: [UInt8]

        public init?(rawReport: [UInt8]) {
            guard let body = S99Protocol.stripReportID(rawReport), body.count >= 7 else {
                return nil
            }
            self.command = body[2]
            self.length = body[3]
            self.address = UInt16(body[4]) | (UInt16(body[5]) << 8)
            self.payload = Array(body.dropFirst(7))
        }
    }

    // MARK: - Single & Multi-Chunk Request Builders

    public static func getBatteryRequest() -> [UInt8] {
        buildReport(command: .getBatteryLevel, length: 6, address: 0)
    }

    public static func getVersionRequests() -> [[UInt8]] {
        [
            buildReport(command: .getVersion, length: 24, address: 0),
            buildReport(command: .getVersion, length: 24, address: 24)
        ]
    }

    public static func restoreFactoryRequest() -> [UInt8] {
        buildReport(command: .restoreFactory, length: 0, address: 0)
    }

    public static func getFunctionInfoRequests() -> [[UInt8]] {
        [
            buildReport(command: .getFunctionInfo, length: 24, address: 0),
            buildReport(command: .getFunctionInfo, length: 24, address: 24)
        ]
    }

    public static func setFunctionInfoRequests(buffer: [UInt8]) -> [[UInt8]] {
        var padded = buffer
        if padded.count < functionInfoByteCount {
            padded.append(contentsOf: repeatElement(0, count: functionInfoByteCount - padded.count))
        }
        return [
            buildReport(command: .setFunctionInfo, length: 24, address: 0, data: Array(padded[0..<24])),
            buildReport(command: .setFunctionInfo, length: 24, address: 24, data: Array(padded[24..<48]))
        ]
    }

    /// How much of a 384-byte table goes over the air: 2.4G leaves out the last 24 bytes, which belong to no key.
    static func matrixBytesTransferred(isDongle: Bool) -> Int { isDongle ? 360 : matrixByteCount }

    /// Generates read requests for 384-byte blocks (keymaps or per-key custom RGB).
    /// Matches official `initLightingData`:
    /// - Wired: QuickStart + 6x56B + 1x48B (total 384B) + QuickEnd
    /// - 2.4G Dongle: 15x24B (0..336 = 360B, matching VGN Web HUB exact offsets 0,24,...,336)
    ///   Wait: 15*24 = 360 covers slots 0..119 (all 99 S99 keys have max index 111 -> byte 335!).
    public static func buildBlockReadRequests(command: Command, isDongle: Bool) -> [[UInt8]] {
        if isDongle {
            var packets: [[UInt8]] = []
            for chunkIdx in 0..<15 {
                let offset = UInt16(chunkIdx * 24)
                packets.append(buildReport(command: command, length: 24, address: offset))
            }
            return packets
        } else {
            var packets: [[UInt8]] = [buildReport(command: .quickStart)]
            let chunks: [(UInt8, UInt16)] = [
                (56, 0), (56, 56), (56, 112), (56, 168), (56, 224), (56, 280), (48, 336)
            ]
            for (len, addr) in chunks {
                packets.append(buildReport(command: command, length: len, address: addr))
            }
            packets.append(buildReport(command: .quickEnd))
            return packets
        }
    }

    /// Generates write requests for 384-byte blocks (keymaps or per-key custom RGB).
    public static func buildBlockWriteRequests(command: Command, data: [UInt8], isDongle: Bool) -> [[UInt8]] {
        var padded = data
        if padded.count < matrixByteCount {
            padded.append(contentsOf: repeatElement(0, count: matrixByteCount - padded.count))
        }
        if isDongle {
            var packets: [[UInt8]] = []
            for chunkIdx in 0..<15 {
                let offset = chunkIdx * 24
                let slice = Array(padded[offset..<min(offset + 24, padded.count)])
                packets.append(buildReport(command: command, length: 24, address: UInt16(offset), data: slice))
            }
            return packets
        } else {
            var packets: [[UInt8]] = [buildReport(command: .quickStart)]
            let chunks: [(Int, Int)] = [
                (56, 0), (56, 56), (56, 112), (56, 168), (56, 224), (56, 280), (48, 336)
            ]
            for (len, offset) in chunks {
                let slice = Array(padded[offset..<min(offset + len, padded.count)])
                packets.append(buildReport(command: command, length: UInt8(len), address: UInt16(offset), data: slice))
            }
            packets.append(buildReport(command: .quickEnd))
            return packets
        }
    }

    // MARK: - 48-Byte Function Info Buffer Codec

    public static func decodeFunctionBuffer(_ buf: [UInt8]) -> (S99LightingState, S99PerformanceState) {
        var lighting = S99LightingState()
        var perf = S99PerformanceState()
        guard buf.count >= 34 else { return (lighting, perf) }

        lighting.enabled = (buf[28] == 0)
        lighting.mode = S99LightingMode(rawValue: buf[1]) ?? .wave
        lighting.brightness = min(4, max(0, Int(buf[2])))
        // Wire speed is inverted relative to UI speed (0..4 <-> 4..0)
        lighting.speed = min(4, max(0, 4 - Int(buf[3])))
        lighting.directionForward = (buf[4] != 0)
        lighting.rainbowChroma = (buf[5] != 0)
        lighting.color = S99RGBColor(r: buf[6], g: buf[7], b: buf[8])

        perf.sleepTimeout = S99SleepTimeout.fromWire(buf[13], buf[14])
        perf.swapWASDArrows = (buf[19] != 0)
        // VGN HUB shows "switch to 6-key rollover" as on when this byte is 0 and writes 0 to enable it.
        perf.nkroEnabled = (buf[20] != 0)
        perf.lockWinKey = (buf[21] != 0)
        perf.pollingRate = S99PollingRate(rawValue: buf[22]) ?? .hz1000
        perf.osModeIsMac = (buf[27] != 0)
        perf.lowLatencySmartSpeedX = (buf[33] != 0)

        return (lighting, perf)
    }

    /// The bytes in which these settings differ from what the keyboard reported, and no others. A value this app does
    /// not know therefore stays as it is, unless the user chooses another for that very setting.
    public static func functionChanges(
        known: [UInt8], lighting: S99LightingState, performance: S99PerformanceState, lightBar: S99LightBarState? = nil
    ) -> [Int: UInt8] {
        guard known.count >= functionInfoByteCount else { return [:] }
        let (oldLighting, oldPerformance) = decodeFunctionBuffer(known)
        var changes: [Int: UInt8] = [:]
        func note<T: Equatable>(_ new: T, _ old: T, _ bytes: [Int: UInt8]) {
            if new != old { changes.merge(bytes) { $1 } }
        }
        note(lighting.mode, oldLighting.mode, [1: lighting.mode.rawValue])
        note(lighting.brightness, oldLighting.brightness, [2: UInt8(min(4, max(0, lighting.brightness)))])
        note(lighting.speed, oldLighting.speed, [3: UInt8(min(4, max(0, 4 - lighting.speed)))])
        note(lighting.directionForward, oldLighting.directionForward, [4: lighting.directionForward ? 1 : 0])
        note(lighting.rainbowChroma, oldLighting.rainbowChroma, [5: lighting.rainbowChroma ? 1 : 0])
        note(lighting.color, oldLighting.color, [6: lighting.color.r, 7: lighting.color.g, 8: lighting.color.b])
        note(lighting.enabled, oldLighting.enabled, [28: lighting.enabled ? 0 : 1])

        let sleep = performance.sleepTimeout.wireBytes
        note(performance.sleepTimeout, oldPerformance.sleepTimeout, [13: sleep.0, 14: sleep.1])
        note(performance.swapWASDArrows, oldPerformance.swapWASDArrows, [19: performance.swapWASDArrows ? 1 : 0])
        note(performance.nkroEnabled, oldPerformance.nkroEnabled, [20: performance.nkroEnabled ? 1 : 0])
        note(performance.lockWinKey, oldPerformance.lockWinKey, [21: performance.lockWinKey ? 1 : 0])
        note(performance.pollingRate, oldPerformance.pollingRate, [22: performance.pollingRate.rawValue])
        note(performance.osModeIsMac, oldPerformance.osModeIsMac, [27: performance.osModeIsMac ? 1 : 0])
        note(performance.lowLatencySmartSpeedX, oldPerformance.lowLatencySmartSpeedX, [33: performance.lowLatencySmartSpeedX ? 1 : 0])

        if let lightBar { changes.merge(lightBar.changes(from: known)) { $1 } }
        return changes
    }

    public static func encodeFunctionBuffer(
        base: [UInt8],
        lighting: S99LightingState,
        performance: S99PerformanceState,
        lightBar: S99LightBarState? = nil
    ) -> [UInt8] {
        var buf = base
        if buf.count < functionInfoByteCount {
            buf.append(contentsOf: repeatElement(0, count: functionInfoByteCount - buf.count))
        }
        for (offset, byte) in functionChanges(known: buf, lighting: lighting, performance: performance, lightBar: lightBar) { buf[offset] = byte }
        return buf
    }

    // MARK: - Battery & Version Parsers

    /// Nil if the answer says nothing; an unknown charge is not an empty battery.
    public static func parseBattery(payload: [UInt8]) -> (percent: Int, isCharging: Bool)? {
        guard let first = payload.first else { return nil }
        let pct = min(100, Int(first))
        // VGN HUB only reads the first byte; the charging flag in the second one is our own reading.
        let charging = payload.count > 1 ? (payload[1] != 0) : false
        return (pct, charging)
    }

    public static func parseFirmwareVersion(secondChunkPayload: [UInt8]) -> String {
        guard secondChunkPayload.count > 5 else { return "--" }
        let hi = String(format: "%X", secondChunkPayload[5])
        let lo = String(format: "%02X", secondChunkPayload[4])
        return "v\(hi).\(lo)"
    }

    // MARK: - Keymap & Custom RGB Matrix Codec

    public static func decodeKeymap(bytes: [UInt8]) -> [Int: S99KeyTuple] {
        var map: [Int: S99KeyTuple] = [:]
        let count = min(matrixKeySlotCount, bytes.count / 3)
        for idx in 0..<count {
            let o = idx * 3
            map[idx] = S99KeyTuple(bytes[o], bytes[o + 1], bytes[o + 2]).normalized
        }
        return map
    }

    public static func applyKeyUpdate(
        baseBytes: [UInt8],
        keyIndex: Int,
        value: S99KeyTuple
    ) -> [UInt8] {
        var buf = baseBytes
        if buf.count < matrixByteCount {
            buf.append(contentsOf: repeatElement(0, count: matrixByteCount - buf.count))
        }
        guard keyIndex >= 0 && keyIndex < matrixKeySlotCount else { return buf }
        let o = keyIndex * 3
        buf[o] = value.b0
        buf[o + 1] = value.b1
        buf[o + 2] = (value.b0 == 20 && value.b2 == 0) ? 255 : value.b2
        return buf
    }

    public static func decodeCustomLighting(bytes: [UInt8]) -> [Int: S99RGBColor] {
        var result: [Int: S99RGBColor] = [:]
        let count = min(matrixKeySlotCount, bytes.count / 3)
        for idx in 0..<count {
            let o = idx * 3
            result[idx] = S99RGBColor(r: bytes[o], g: bytes[o + 1], b: bytes[o + 2])
        }
        return result
    }

    public static func applyCustomKeyColor(
        baseBytes: [UInt8],
        keyIndex: Int,
        color: S99RGBColor
    ) -> [UInt8] {
        var buf = baseBytes
        if buf.count < matrixByteCount {
            buf.append(contentsOf: repeatElement(0, count: matrixByteCount - buf.count))
        }
        guard keyIndex >= 0 && keyIndex < matrixKeySlotCount else { return buf }
        let o = keyIndex * 3
        buf[o] = color.r
        buf[o + 1] = color.g
        buf[o + 2] = color.b
        return buf
    }

    // MARK: - Binary Macro Table Encoder (Command 21 / 0x15)

    /// Only for macros without `problems`: an empty one in between would get the same address as the next.
    /// Encodes all macros into the exact Weisheng binary table format (Hc + zc[] + (Gc + Wc[])[]):
    /// - 16-byte header: validFlag=0x55AA (21930 LE), useLen (UInt16 LE), macroCount (UInt16 LE), 10 zero bytes
    /// - 2-byte offset per macro (UInt16 LE)
    /// - For each non-empty macro: 4-byte action count (UInt32 LE), followed by 4-byte events:
    ///   [delayLo, delayHi, keyFlags = (type | (isKeyDown ? 0x80 : 0x00)), hidKeyCode]
    ///   where type = 10 (keyboard) or 1 (mouse)
    public static func encodeMacroTableBytes(macros: [S99MacroDefinition]) -> [UInt8] {
        let totalEvents = macros.reduce(0) { $0 + $1.events.count }
        let addrTableLen = 2 * macros.count
        // VGN HUB counts a 4-byte action header for every macro here, including empty ones.
        let useLen = 16 + addrTableLen + 4 * macros.count + 4 * totalEvents

        var out: [UInt8] = []
        out.reserveCapacity(useLen)

        // Hc: 16-byte header
        let validFlag: UInt16 = 0x55AA // 21930
        let useLen16 = UInt16(min(useLen, Int(UInt16.max)))
        let macroCount16 = UInt16(min(macros.count, Int(UInt16.max)))
        out.append(UInt8(validFlag & 0xFF))
        out.append(UInt8((validFlag >> 8) & 0xFF))
        out.append(UInt8(useLen16 & 0xFF))
        out.append(UInt8((useLen16 >> 8) & 0xFF))
        out.append(UInt8(macroCount16 & 0xFF))
        out.append(UInt8((macroCount16 >> 8) & 0xFF))
        out.append(contentsOf: repeatElement(0, count: 10))

        // zc[]: 2-byte address table
        var runningOffset = 16 + addrTableLen
        for i in 0..<macros.count {
            if i > 0 && !macros[i - 1].events.isEmpty {
                runningOffset += 4 + 4 * macros[i - 1].events.count
            }
            out.append(UInt8(runningOffset & 0xFF))
            out.append(UInt8((runningOffset >> 8) & 0xFF))
        }

        // Gc + Wc[]: macro action blocks
        for macro in macros {
            let count = macro.events.count
            guard count > 0 else { continue }
            let count32 = UInt32(count)
            out.append(UInt8(count32 & 0xFF))
            out.append(UInt8((count32 >> 8) & 0xFF))
            out.append(UInt8((count32 >> 16) & 0xFF))
            out.append(UInt8((count32 >> 24) & 0xFF))

            for ev in macro.events {
                let delay = ev.delayMs
                let keyType: UInt8 = ev.isMouse ? 1 : 10
                let statusBit: UInt8 = ev.isKeyDown ? 0x80 : 0x00
                out.append(UInt8(delay & 0xFF))
                out.append(UInt8((delay >> 8) & 0xFF))
                out.append(keyType | statusBit)
                out.append(ev.hidKeyCode)
            }
        }
        return out
    }

    /// VGN HUB stops at this many events.
    public static let maximumMacroEvents = 62
    /// A key names its macro with one byte. How many the keyboard really has room for is not known.
    public static let maximumMacros = 256
    /// The table's own length field has 16 bits.
    static let maximumMacroTableLength = 0xFFFF

    /// What keeps these macros from being written. Cutting one short or skipping it would make keys play the wrong one.
    public static func problems(in macros: [S99MacroDefinition]) -> [S99MacroProblem] {
        var problems: [S99MacroProblem] = []
        if macros.count > maximumMacros { problems.append(.tooMany(macros.count)) }
        for macro in macros {
            let name = macro.name.isEmpty ? "未命名" : macro.name
            if macro.events.isEmpty { problems.append(.empty(name)); continue }
            if macro.events.count > maximumMacroEvents { problems.append(.tooLong(name, macro.events.count)) }
            // A key that is never let go would stay down after the macro.
            var held: [Int: (step: Int, label: String)] = [:]
            for (position, event) in macro.events.enumerated() {
                let key = Int(event.hidKeyCode) + (event.isMouse ? 256 : 0)
                if !event.isKeyDown { held[key] = nil } else if held[key] == nil {
                    held[key] = (position + 1, event.isMouse ? "鼠标键" : S99KeyCatalog.hidUsageName(event.hidKeyCode))
                }
            }
            problems += held.values.sorted { $0.step < $1.step }.map { .neverReleased(name, step: $0.step, key: $0.label) }
        }
        if problems.isEmpty, !macros.isEmpty, encodeMacroTableBytes(macros: macros).count > maximumMacroTableLength { problems.append(.tableTooLong) }
        return problems
    }

    public static func buildMacroWriteRequests(macros: [S99MacroDefinition], isDongle: Bool) throws -> [[UInt8]] {
        guard !macros.isEmpty else { return [] }
        if let problem = problems(in: macros).first { throw problem }
        let blob = encodeMacroTableBytes(macros: macros)
        let chunkSize = isDongle ? 24 : 56
        var packets: [[UInt8]] = []
        var offset = 0
        while offset < blob.count {
            let sliceEnd = min(offset + chunkSize, blob.count)
            let chunk = Array(blob[offset..<sliceEnd])
            let wireLen = UInt8(isDongle ? 24 : chunk.count)
            packets.append(buildReport(command: .setMacro, length: wireLen, address: UInt16(offset), data: chunk))
            offset += chunkSize
        }
        return packets
    }

    // MARK: - Typed by hand

    /// Turns hex digits into a request. Only complete reads get through: the diagnostics page is for looking.
    static func diagnosticRequest(hex: String) throws -> [UInt8] {
        let digits = hex.replacingOccurrences(of: "0x", with: "", options: .caseInsensitive).filter { !$0.isWhitespace && $0 != "," }
        guard !digits.isEmpty, digits.count % 2 == 0, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw S99HIDError.refused("报文要写成两位一组的十六进制，例如 00 00 05 18 00 00 00")
        }
        var bytes = stride(from: 0, to: digits.count, by: 2).map { i in
            UInt8(digits.dropFirst(i).prefix(2), radix: 16)!
        }
        if bytes.first == reportID { bytes.removeFirst() }
        guard (7...payloadLength).contains(bytes.count) else { throw S99HIDError.refused("报文至少要有 7 个字节（报告编号除外），最多 \(payloadLength) 个") }
        guard let command = Command(rawValue: bytes[2]), command.isRead else { throw S99HIDError.refused("诊断页只发送已知的读取命令，不会改动键盘") }
        guard bytes[0] == 0, bytes[1] == 0, (1...56).contains(bytes[3]) else { throw S99HIDError.refused("报文头不对：前两个字节应为 00，长度应在 1 到 56 之间") }
        return [reportID] + bytes + [UInt8](repeating: 0, count: payloadLength - bytes.count)
    }
}

public enum S99MacroProblem: LocalizedError, Equatable, Sendable {
    case empty(String)
    case neverReleased(String, step: Int, key: String)
    case tooLong(String, Int)
    case tooMany(Int)
    case tableTooLong

    public var errorDescription: String? {
        switch self {
        case .empty(let name): return "「\(name)」还没有内容，先录一段或删掉它"
        case .neverReleased(let name, let step, let key): return "「\(name)」第 \(step) 步按下的 \(key) 一直没有松开"
        case .tooLong(let name, let count): return "「\(name)」有 \(count) 步，最多 \(S99Protocol.maximumMacroEvents) 步"
        case .tooMany(let count): return "有 \(count) 个宏，最多 \(S99Protocol.maximumMacros) 个"
        case .tableTooLong: return "所有宏加起来太长，放不进一张宏表"
        }
    }
}
