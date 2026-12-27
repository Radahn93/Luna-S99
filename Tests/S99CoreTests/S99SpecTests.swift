import XCTest
@testable import S99Core

/// `spec/s99-protocol.json` describes the protocol for other programs. It must say what this code does.
final class S99SpecTests: XCTestCase {
    private lazy var spec: [String: Any] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("spec/s99-protocol.json")
        return (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
    }()

    private func list(_ key: String) -> [[String: Any]] { spec[key] as? [[String: Any]] ?? [] }
    private func hex(_ value: Any?) -> Int? { (value as? String).flatMap { Int($0.dropFirst(2), radix: 16) } }

    func testDevice() throws {
        let device = try XCTUnwrap(spec["device"] as? [String: Any])
        XCTAssertEqual(hex(device["vendor_id"]), S99Protocol.vendorID)
        let products = device["product_ids"] as? [String: Any]
        XCTAssertEqual(hex(products?["usb_wired"]), S99Protocol.wiredProductID)
        XCTAssertEqual(hex(products?["dongle_2_4g"]), S99Protocol.dongleProductID)
        let control = device["control_interface"] as? [String: Any]
        XCTAssertEqual(hex(control?["usage_page"]), S99Protocol.vendorUsagePage)
        XCTAssertEqual(hex(control?["usage"]), S99Protocol.vendorUsage)
        XCTAssertEqual(control?["report_id"] as? Int, Int(S99Protocol.reportID))
        XCTAssertEqual(control?["report_length"] as? Int, S99Protocol.reportLengthWithID)
    }

    func testReportLayoutAndCommands() throws {
        let report = S99Protocol.buildReport(command: .setMacro, length: 24, address: 0x0102, data: [0xEE])
        let offsets = Dictionary(uniqueKeysWithValues: list("report_layout").compactMap { row in
            (row["field"] as? String).flatMap { $0 == "reserved" ? nil : ($0, row["offset"] as? Int ?? -1) }
        })
        XCTAssertEqual(report[try XCTUnwrap(offsets["command"])], 21)
        XCTAssertEqual(report[try XCTUnwrap(offsets["length"])], 24)
        XCTAssertEqual(report[try XCTUnwrap(offsets["address"])], 0x02)
        XCTAssertEqual(report[try XCTUnwrap(offsets["data"])], 0xEE)
        for row in list("commands") {
            let command = try XCTUnwrap((row["code"] as? Int).flatMap { S99Protocol.Command(rawValue: UInt8($0)) })
            XCTAssertEqual(row["name"] as? String, "\(command)")
        }
        XCTAssertEqual(list("commands").count, 15)
    }

    func testNamedModes() {
        XCTAssertEqual(list("lighting_modes").count, S99LightingMode.allCases.count)
        for mode in S99LightingMode.allCases {
            let row = list("lighting_modes").first { $0["code"] as? Int == Int(mode.rawValue) }
            XCTAssertEqual(row?["name"] as? String, "\(mode)")
            XCTAssertEqual(row?["name_zh"] as? String, mode.displayName)
        }
        for mode in S99LightBarMode.allCases {
            let row = list("light_bar_modes").first { $0["code"] as? Int == Int(mode.rawValue) }
            XCTAssertEqual(row?["name"] as? String, "\(mode)")
            XCTAssertEqual(row?["name_zh"] as? String, mode.displayName)
        }
        XCTAssertEqual(list("light_bar_colors").compactMap { $0["name_zh"] as? String }, S99LightBarState.palette.map(\.name))
    }

    /// Changes one setting at a time and looks which byte moves.
    func testFunctionInfoOffsets() throws {
        let info = try XCTUnwrap(spec["function_info"] as? [String: Any])
        XCTAssertEqual(info["size"] as? Int, S99Protocol.functionInfoByteCount)
        let rows = info["fields"] as? [[String: Any]] ?? []
        let base = [UInt8](repeating: 0, count: 48)
        func bytes(_ change: (inout S99LightingState, inout S99PerformanceState, inout S99LightBarState) -> Void) -> [UInt8] {
            var lighting = S99LightingState(), performance = S99PerformanceState(), bar = S99LightBarState(functionBuffer: base)
            change(&lighting, &performance, &bar)
            return S99Protocol.encodeFunctionBuffer(base: base, lighting: lighting, performance: performance, lightBar: bar)
        }
        let plain = bytes { _, _, _ in }
        func moved(_ change: (inout S99LightingState, inout S99PerformanceState, inout S99LightBarState) -> Void) -> [Int] {
            let changed = bytes(change)
            return plain.indices.filter { plain[$0] != changed[$0] }
        }
        let found: [String: [Int]] = [
            "lighting.mode": moved { l, _, _ in l.mode = .meteor }, "lighting.brightness": moved { l, _, _ in l.brightness = 1 },
            "lighting.speed": moved { l, _, _ in l.speed = 0 }, "lighting.direction": moved { l, _, _ in l.directionForward.toggle() },
            "lighting.rainbow": moved { l, _, _ in l.rainbowChroma.toggle() }, "lighting.red": moved { l, _, _ in l.color.r = 9 },
            "lighting.green": moved { l, _, _ in l.color.g = 9 }, "lighting.blue": moved { l, _, _ in l.color.b = 9 },
            "lighting.disabled": moved { l, _, _ in l.enabled = false },
            "performance.swap_wasd_arrows": moved { _, p, _ in p.swapWASDArrows.toggle() }, "performance.nkro": moved { _, p, _ in p.nkroEnabled.toggle() },
            "performance.lock_win": moved { _, p, _ in p.lockWinKey.toggle() }, "performance.polling_rate": moved { _, p, _ in p.pollingRate = .hz125 },
            "performance.mac_layout": moved { _, p, _ in p.osModeIsMac.toggle() }, "performance.smart_speed_x": moved { _, p, _ in p.lowLatencySmartSpeedX.toggle() },
            "light_bar.mode": moved { _, _, b in b.rawMode = 2 }, "light_bar.brightness": moved { _, _, b in b.brightness = 3 },
            "light_bar.speed": moved { _, _, b in b.speed = 1 }, "light_bar.rainbow": moved { _, _, b in b.rainbow.toggle() }, "light_bar.color": moved { _, _, b in b.rawColor = 5 }
        ]
        for (field, offsets) in found {
            XCTAssertEqual(rows.first { $0["field"] as? String == field }?["offset"] as? Int, offsets.first, field)
            XCTAssertEqual(offsets.count, 1, field)
        }
        XCTAssertEqual(moved { _, p, _ in p.sleepTimeout = .min30 }, [13, 14])
        XCTAssertEqual(rows.count, found.count + 2, "a field is missing on one side")
    }

    func testKeyValuesAndMacros() throws {
        let types = Dictionary(uniqueKeysWithValues: ((spec["key_matrix"] as? [String: Any])?["value_types"] as? [[String: Any]] ?? []).compactMap { row in
            (row["name"] as? String).map { ($0, UInt8(row["byte0"] as? Int ?? 255)) }
        })
        XCTAssertEqual(types["disabled"], S99KeyTuple.disabled.b0)
        XCTAssertEqual(types["mouse_button"], S99KeyTuple.mouseButton(mask: 1).b0)
        XCTAssertEqual(types["rapid_fire"], S99KeyTuple.rapidFire(delayMs: 5, count: 1).b0)
        XCTAssertEqual(types["key"], S99KeyTuple.key(hidUsage: 4).b0)
        XCTAssertEqual(types["consumer"], S99KeyTuple.consumerMedia(usage16: 0xCD).b0)
        XCTAssertEqual(types["system_power"], S99KeyTuple.systemPower(mask: 1).b0)
        XCTAssertEqual(types["macro_loop"], S99KeyTuple.macro(index: 0, mode: .holdLoop).b0)
        XCTAssertEqual(types["macro_repeat"], S99KeyTuple.macro(index: 0, mode: .repeatCount).b0)
        XCTAssertEqual(types["fn"], S99KeyTuple.fnKey.b0)
        XCTAssertEqual(types.count, 9)

        let table = try XCTUnwrap(spec["macro_table"] as? [String: Any])
        let blob = S99Protocol.encodeMacroTableBytes(macros: [S99MacroDefinition(name: "a", events: [S99MacroEvent(isKeyDown: true, hidKeyCode: 4, keyLabel: "A", delayMs: 0x0102)])])
        XCTAssertEqual(hex(table["magic"]), Int(blob[0]) | Int(blob[1]) << 8)
        XCTAssertEqual(table["header_size"] as? Int, 16)
        XCTAssertEqual(Array(blob[16..<18]), [18, 0], "the first macro starts right behind the offsets")
        XCTAssertEqual(Array(blob[18..<26]), [1, 0, 0, 0, 0x02, 0x01, 0x8A, 4])
    }
}
