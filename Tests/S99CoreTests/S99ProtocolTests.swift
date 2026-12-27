import XCTest
@testable import S99Core

final class S99ProtocolTests: XCTestCase {
    func testLayoutIntegrity() {
        XCTAssertEqual(S99LayoutData.keys.count, 99, "VGN S99 must have exactly 99 physical keys")
        let indices = Set(S99LayoutData.keys.map(\.index))
        XCTAssertEqual(indices.count, 99, "Every key must have a unique matrix index")
        XCTAssertTrue(indices.allSatisfy { $0 >= 0 && $0 < 128 })
        XCTAssertEqual(S99LayoutData.defaultNormalBytes.count, 384)
    }

    func testBatteryPacketAndParsing() {
        let req = S99Protocol.getBatteryRequest()
        XCTAssertEqual(req.count, 64)
        XCTAssertEqual(req[0], 0x04) // Report ID
        XCTAssertEqual(req[1], 0x00)
        XCTAssertEqual(req[2], 0x00)
        XCTAssertEqual(req[3], 26)   // GetBatterLevel (0x1A)
        XCTAssertEqual(req[4], 6)

        // Simulate 64-byte macOS input report with Report ID 0x04
        var rawResp = [UInt8](repeating: 0, count: 64)
        rawResp[0] = 0x04
        rawResp[3] = 26
        rawResp[4] = 6
        rawResp[8] = 87  // 87% battery
        rawResp[9] = 1   // charging
        let parsed = S99Protocol.ParsedResponse(rawReport: rawResp)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.command, 26)
        let batt = S99Protocol.parseBattery(payload: parsed!.payload)
        XCTAssertEqual(batt?.percent, 87)
        XCTAssertEqual(batt?.isCharging, true)
    }

    func testFunctionBufferRoundTrip() {
        var lighting = S99LightingState()
        lighting.enabled = true
        lighting.mode = .breathing
        lighting.brightness = 3
        lighting.speed = 4 // UI speed 4 -> wire speed 0
        lighting.directionForward = false
        lighting.rainbowChroma = false
        lighting.color = S99RGBColor(r: 0x12, g: 0x34, b: 0x56)

        var perf = S99PerformanceState()
        perf.osModeIsMac = true
        perf.pollingRate = .hz500
        perf.sleepTimeout = .min10
        perf.lowLatencySmartSpeedX = true
        perf.lockWinKey = true
        perf.nkroEnabled = true
        perf.swapWASDArrows = true

        let encoded = S99Protocol.encodeFunctionBuffer(
            base: Array(repeating: 0, count: 48),
            lighting: lighting,
            performance: perf
        )

        XCTAssertEqual(encoded[1], S99LightingMode.breathing.rawValue)
        XCTAssertEqual(encoded[2], 3)
        XCTAssertEqual(encoded[3], 0) // Inverted speed
        XCTAssertEqual(encoded[4], 0)
        XCTAssertEqual(encoded[5], 0)
        XCTAssertEqual(encoded[6], 0x12)
        XCTAssertEqual(encoded[7], 0x34)
        XCTAssertEqual(encoded[8], 0x56)
        XCTAssertEqual(encoded[13], 88) // 10 min = 600s = 0x0258 -> (88, 2)
        XCTAssertEqual(encoded[14], 2)
        XCTAssertEqual(encoded[19], 1)
        XCTAssertEqual(encoded[20], 1) // NKRO on; VGN HUB writes 0 for 6-key rollover
        XCTAssertEqual(encoded[21], 1)
        XCTAssertEqual(encoded[22], 1) // 500Hz
        XCTAssertEqual(encoded[27], 1) // macOS
        XCTAssertEqual(encoded[28], 0) // Light ON
        XCTAssertEqual(encoded[33], 1) // SmartSpeedX

        let (decLight, decPerf) = S99Protocol.decodeFunctionBuffer(encoded)
        XCTAssertEqual(decLight, lighting)
        XCTAssertEqual(decPerf, perf)
    }

    func testBlockChunkingWiredVsDongle() {
        let wiredReqs = S99Protocol.buildBlockReadRequests(command: .readKey, isDongle: false)
        // QuickStart + 7 chunks (6x56 + 1x48 = 384) + QuickEnd = 9 packets
        XCTAssertEqual(wiredReqs.count, 9)
        XCTAssertEqual(wiredReqs.first?[3], S99Protocol.Command.quickStart.rawValue)
        XCTAssertEqual(wiredReqs.last?[3], S99Protocol.Command.quickEnd.rawValue)
        XCTAssertEqual(wiredReqs[7][4], 48)
        XCTAssertEqual(UInt16(wiredReqs[7][5]) | (UInt16(wiredReqs[7][6]) << 8), 336)

        let dongleReqs = S99Protocol.buildBlockReadRequests(command: .readKey, isDongle: true)
        XCTAssertEqual(dongleReqs.count, 15)
        XCTAssertEqual(dongleReqs[0][4], 24)
        XCTAssertEqual(UInt16(dongleReqs[14][5]) | (UInt16(dongleReqs[14][6]) << 8), 336)
    }

    func testMacroBinaryEncoder() {
        let m1 = S99MacroDefinition(name: "Copy", events: [
            S99MacroEvent(isMouse: false, isKeyDown: true, hidKeyCode: 227, keyLabel: "Cmd", delayMs: 20),
            S99MacroEvent(isMouse: false, isKeyDown: true, hidKeyCode: 6, keyLabel: "C", delayMs: 30),
            S99MacroEvent(isMouse: false, isKeyDown: false, hidKeyCode: 6, keyLabel: "C", delayMs: 15),
            S99MacroEvent(isMouse: false, isKeyDown: false, hidKeyCode: 227, keyLabel: "Cmd", delayMs: 10)
        ])
        let blob = S99Protocol.encodeMacroTableBytes(macros: [m1])
        // 16 (header) + 2 (1 offset) + 4 (count) + 4*4 (events) = 38 bytes
        XCTAssertEqual(blob.count, 38)
        // Valid flag 0x55AA (LE)
        XCTAssertEqual(blob[0], 0xAA)
        XCTAssertEqual(blob[1], 0x55)
        // UseLen = 38
        XCTAssertEqual(blob[2], 38)
        XCTAssertEqual(blob[3], 0)
        // MacroCount = 1
        XCTAssertEqual(blob[4], 1)
        // First macro offset = 18
        XCTAssertEqual(blob[16], 18)
        XCTAssertEqual(blob[17], 0)
        // Action count = 4
        XCTAssertEqual(blob[18], 4)
        // First event: delay=20, flags=10 | 0x80 = 0x8A, hid=227
        XCTAssertEqual(blob[22], 20)
        XCTAssertEqual(blob[23], 0)
        XCTAssertEqual(blob[24], 0x8A)
        XCTAssertEqual(blob[25], 227)

        let donglePkts = try! S99Protocol.buildMacroWriteRequests(macros: [m1], isDongle: true)
        XCTAssertEqual(donglePkts.count, 2)
        XCTAssertEqual(donglePkts[0][3], S99Protocol.Command.setMacro.rawValue)
    }

    func testKeyTupleRapidFireNormalization() {
        var bytes = S99LayoutData.defaultNormalBytes
        bytes = S99Protocol.applyKeyUpdate(baseBytes: bytes, keyIndex: 15, value: .rapidFire(delayMs: 50, count: 0))
        // Stored on wire as 255 for infinite rapid-fire
        XCTAssertEqual(bytes[15 * 3], 20)
        XCTAssertEqual(bytes[15 * 3 + 1], 50)
        XCTAssertEqual(bytes[15 * 3 + 2], 255)
        // Decoded back to 0
        let decoded = S99Protocol.decodeKeymap(bytes: bytes)
        XCTAssertEqual(decoded[15], S99KeyTuple(20, 50, 0))
    }
}

final class S99LightBarTests: XCTestCase {
    func testOnlyChangedSettingsAreWritten() {
        // Unknown values must survive a change to something else.
        var buffer = (0..<48).map { UInt8($0) &+ 100 }
        buffer[26] = 9; buffer[29] = 3; buffer[30] = 1; buffer[31] = 7; buffer[32] = 42
        var bar = S99LightBarState(functionBuffer: buffer)
        XCTAssertNil(bar.mode)
        XCTAssertEqual(bar.brightness, 3)
        XCTAssertEqual(bar.speed, 3)
        XCTAssertTrue(bar.rainbow)

        XCTAssertEqual(bar.changes(from: buffer), [:])

        bar.mode = .breathing
        bar.speed = 0
        XCTAssertEqual(bar.changes(from: buffer), [26: 2, 30: 4])
    }

    /// Read from an S99 Pro (firmware 1.14, 2.4G) on 25 December 2026, after Fn+Home had switched the bar off.
    private let captured: [UInt8] = [
        0x00, 0x03, 0x04, 0x02, 0x00, 0x00, 0x7F, 0x00, 0x7F, 0x00, 0x00, 0x00, 0x00, 0xB4, 0x00, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x04, 0x01, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    ]

    func testSettingsReadFromARealKeyboard() {
        let (lighting, performance) = S99Protocol.decodeFunctionBuffer(captured)
        XCTAssertTrue(lighting.enabled)
        XCTAssertEqual(lighting.mode, .windingPath)
        XCTAssertEqual(lighting.color, S99RGBColor(hex: "#7F007F"))
        XCTAssertTrue(performance.osModeIsMac)
        XCTAssertTrue(performance.nkroEnabled)
        let bar = S99LightBarState(functionBuffer: captured)
        XCTAssertEqual(bar.mode, .off)
        XCTAssertTrue(bar.isOff)
        // Writing back what was read must change nothing.
        XCTAssertEqual(S99Protocol.encodeFunctionBuffer(base: captured, lighting: lighting, performance: performance, lightBar: bar), captured)
    }

    func testSwitchingTheBarOffMakesItDarkAndRemembersNothingWrong() {
        var bar = S99LightBarState(functionBuffer: captured)
        bar.select(.breathing, brightness: 3)
        XCTAssertEqual([bar.rawMode, UInt8(bar.brightness)], [2, 4])
        bar.select(.off, brightness: 3)
        // Mode 4 from the host would freeze the last frame instead.
        XCTAssertEqual([bar.rawMode, UInt8(bar.brightness)], [3, 0])
        XCTAssertTrue(bar.isOff)
        XCTAssertNil(bar.previewColor(at: 0.5, time: 1))
        bar.select(.flow, brightness: 3)
        XCTAssertEqual([bar.rawMode, UInt8(bar.brightness)], [0, 3])
    }

    func testLightingChangesLeaveTheBarAlone() {
        var base = [UInt8](repeating: 0, count: 48)
        base[26] = 3; base[29] = 2; base[30] = 1; base[31] = 0; base[32] = 5
        let encoded = S99Protocol.encodeFunctionBuffer(base: base, lighting: S99LightingState(), performance: S99PerformanceState())
        XCTAssertEqual([encoded[26], encoded[29], encoded[30], encoded[31], encoded[32]], [3, 2, 1, 0, 5])
    }

    func testConnectionColoursFollowTheManual() {
        XCTAssertNil(S99ConnectionCue(mode: .disconnected, productName: "VGN S99"))
        let slots = ["VGN S99-1", "VGN S99-2", "VGN S99-3"].compactMap { S99ConnectionCue(mode: .bluetoothLE, productName: $0)?.color }
        XCTAssertEqual(Set(slots).count, 3)
        XCTAssertGreaterThan(slots[1].r, slots[1].g) // purple, as seen on the second slot
        let green = S99ConnectionCue(mode: .dongle24G, productName: "VGN S99 2.4G Dongle")!.color
        XCTAssertGreaterThan(green.g, max(green.r, green.b))
    }
}
