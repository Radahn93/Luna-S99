import IOKit.hid
import XCTest
import SimulatedKeyboard
@testable import S99Core

/// What happens when the keyboard does not behave: nothing may be written on the strength of a reading that is not whole,
/// nothing may reach another keyboard, and success is only claimed after everything has been compared.
final class S99LinkTests: XCTestCase {
    private let caps = 48, f1 = 1
    private let escape = S99KeyTuple.key(hidUsage: 41), copy = S99KeyTuple.normalKey(hidUsage: 6, modifiers: 0x08)
    private let link = S99KeyboardLink(timing: S99Timing(answer: 0.015, pace: 0))
    private let modes: [S99ConnectionMode] = [.wired, .dongle24G]

    private func write(_ keys: [S99KeyLayer: [Int: S99KeyTuple]], macros: [S99MacroDefinition]? = nil, on session: S99SessionID) async throws -> S99KeyWriteReport {
        try await link.writeKeys(on: session, S99KeyWrite(keys: keys, macros: macros)) { _ in }
    }

    private func error<T>(_ body: () async throws -> T) async -> Error? {
        do { _ = try await body(); return nil } catch { return error }
    }

    // MARK: - When all is well

    func testOnlyTheEditedKeyChanges() async throws {
        for mode in modes {
            let keyboard = SimulatedKeyboard(mode)
            keyboard.setKey(34, .consumerMedia(usage16: 0xE2))
            let before = keyboard.normal, session = link.open(keyboard)
            let report = try await write([.normal: [caps: escape]], on: session)
            XCTAssertTrue(report.isComplete)
            XCTAssertEqual(report.layers[.normal]?.outcome, .confirmed)
            XCTAssertEqual(report.layers[.fn]?.outcome, .unchanged)
            XCTAssertEqual(keyboard.changedKeys(since: before), [caps])
            XCTAssertEqual(Set(keyboard.writes.map(\.command)), [9])
            XCTAssertEqual(keyboard.writes.count, mode == .wired ? 7 : 15)
        }
    }

    func testAValueTheKeyboardHoldsAlreadyIsNotWritten() async throws {
        let keyboard = SimulatedKeyboard(.wired)
        let report = try await write([.normal: [caps: keyboard.key(caps)]], on: link.open(keyboard))
        XCTAssertTrue(report.isComplete)
        XCTAssertTrue(keyboard.writes.isEmpty)
    }

    func testRapidFireUntilReleasedReadsBackAsTheSame() async throws {
        let keyboard = SimulatedKeyboard(.wired)
        let report = try await write([.normal: [caps: .rapidFire(delayMs: 30, count: 0)]], on: link.open(keyboard))
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(keyboard.normal[caps * 3 + 2], 255)
    }

    // MARK: - Readings that are not whole

    func testNothingIsWrittenAfterAnIncompleteReading() async throws {
        for mode in modes {
            let chunks = S99Protocol.buildBlockReadRequests(command: .readKey, isDongle: mode == .dongle24G).filter { $0[3] == 8 }
            for (command, layer) in [(UInt8(8), S99KeyLayer.normal), (38, .fn)] {
                for chunk in chunks {
                    let address = Int(chunk[5]) | Int(chunk[6]) << 8, length = Int(chunk[4])
                    let faults: [SimulatedKeyboard.Fault] = [
                        .short(0), .short(3), .short(length - 1), .length(0), .length(UInt8(length - 1)), .length(UInt8(length + 1)), .address(UInt16(address + 24)), .silence(isStored: false)
                    ]
                    for fault in faults {
                        let keyboard = SimulatedKeyboard(mode)
                        keyboard.fault = { _, request in request.command == command && request.address == address ? fault : nil }
                        let session = link.open(keyboard)
                        let problem = await error { try await self.write([.normal: [self.caps: self.escape]], on: session) }
                        XCTAssertNotNil(problem, "\(mode) \(layer) at \(address), \(fault)")
                        XCTAssertTrue(keyboard.writes.isEmpty, "\(mode) \(layer) at \(address), \(fault)")
                        let reading = await error { try await self.link.readMatrix(layer.region, on: session) }
                        XCTAssertNotNil(reading)
                    }
                }
            }
        }
    }

    func testSettingsNeedBothHalvesWhole() async {
        for mode in modes {
            for address in [0, 24] {
                for fault in [SimulatedKeyboard.Fault.short(3), .short(23), .length(0), .silence(isStored: false)] {
                    let keyboard = SimulatedKeyboard(mode)
                    keyboard.fault = { _, request in request.command == 5 && request.address == address ? fault : nil }
                    let session = link.open(keyboard)
                    let reading = await error { try await self.link.readSettings(on: session) }
                    XCTAssertNotNil(reading)
                    let writing = await error { try await self.link.updateSettings(on: session) { _ in [28: 1] } }
                    XCTAssertNotNil(writing)
                    XCTAssertTrue(keyboard.writes.isEmpty)
                }
            }
        }
    }

    func testOneBadAnswerIsAskedForAgain() async throws {
        let keyboard = SimulatedKeyboard(.dongle24G)
        var isFirst = true
        keyboard.fault = { _, request in
            guard request.command == 8, request.address == 48, isFirst else { return nil }
            isFirst = false
            return .short(3)
        }
        let bytes = try await link.readMatrix(.normalLayer, on: link.open(keyboard))
        XCTAssertEqual(bytes, keyboard.normal)
    }

    func testBatteryWithoutAValueIsNotAnEmptyBattery() async {
        XCTAssertNil(S99Protocol.parseBattery(payload: []))
        let keyboard = SimulatedKeyboard(.dongle24G)
        keyboard.fault = { _, _ in .short(0) }
        let session = link.open(keyboard)
        let problem = await error { try await self.link.readBattery(on: session) }
        XCTAssertEqual(problem as? S99HIDError, .incompleteAnswer("cmd=26 addr=0"))
    }

    // MARK: - Another keyboard in between

    func testAnotherKeyboardGetsNothingOfAnOperationUnderWay() async throws {
        let macro = S99MacroDefinition(name: "a", events: [.init(isKeyDown: true, hidKeyCode: 4, keyLabel: ""), .init(isKeyDown: false, hidKeyCode: 4, keyLabel: "")])
        for (from, to) in [(S99ConnectionMode.wired, S99ConnectionMode.wired), (.wired, .dongle24G), (.dongle24G, .wired), (.dongle24G, .dongle24G)] {
            let trial = SimulatedKeyboard(from)
            let plan: [S99KeyLayer: [Int: S99KeyTuple]] = [.normal: [caps: escape, 13: .macro(index: 0, mode: .repeatCount)], .fn: [f1: copy]]
            _ = try await write(plan, macros: [macro], on: link.open(trial))
            for position in trial.requests.indices {
                let a = SimulatedKeyboard(from), b = SimulatedKeyboard(to)
                b.setKey(34, .consumerMedia(usage16: 0xE2))
                let normal = b.normal, fn = b.fn
                a.fault = { [link] _, request in
                    if request.position == position { link.open(b) }
                    return nil
                }
                let session = link.open(a)
                do {
                    let report = try await write(plan, macros: [macro], on: session)
                    // The very last packet over USB only says goodbye; by then everything has been compared.
                    let isOver = position == trial.requests.count - 1 && from == .wired
                    XCTAssertEqual(report.isComplete, isOver, "\(from) to \(to) at \(position)")
                } catch {
                    XCTAssertEqual(error as? S99HIDError, .deviceChanged)
                    XCTAssertTrue(a.writes.isEmpty, "an error says that nothing has been written")
                }
                XCTAssertTrue(b.requests.isEmpty, "\(from) to \(to) at \(position)")
                XCTAssertEqual(b.normal, normal)
                XCTAssertEqual(b.fn, fn)
                // What belonged to the first keyboard is refused on the second as well.
                let late = await error { try await self.link.updateSettings(on: session) { _ in [28: 1] } }
                XCTAssertEqual(late as? S99HIDError, .deviceChanged)
                XCTAssertTrue(b.requests.isEmpty)
            }
        }
    }

    func testPullingThePlugEndsTheWaitAtOnce() async {
        let link = S99KeyboardLink(timing: S99Timing(answer: 5, pace: 0))
        let keyboard = SimulatedKeyboard(.wired)
        keyboard.fault = { _, request in
            if request.position == 3 { DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { link.close() } }
            return request.position == 3 ? .silence(isStored: false) : nil
        }
        let session = link.open(keyboard), start = Date()
        let problem = await error { try await link.readMatrix(.normalLayer, on: session) }
        XCTAssertEqual(problem as? S99HIDError, .deviceChanged)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        XCTAssertNil(link.current)
    }

    func testALateAnswerFromTheOldKeyboardCountsForNothing() async throws {
        let a = SimulatedKeyboard(.wired), b = SimulatedKeyboard(.wired)
        _ = link.open(a)
        let late = a.onReport
        let session = link.open(b)
        XCTAssertNil(a.onReport)
        b.fault = { _, request in
            // Same command and address, from the keyboard that has gone.
            if request.command == 26 { late?([4, 0, 0, 26, 6, 0, 0, 0, 1] + [UInt8](repeating: 0, count: 55)) }
            return nil
        }
        let battery = try await link.readBattery(on: session)
        XCTAssertEqual(battery.percent, 80)
    }

    // MARK: - After writing

    func testAKeyNobodyTouchedIsReported() async throws {
        for mode in modes {
            let keyboard = SimulatedKeyboard(mode)
            keyboard.afterStoring = { keyboard, _ in keyboard.setKey(1, .disabled) }
            let report = try await write([.normal: [caps: escape], .fn: [f1: copy]], on: link.open(keyboard))
            XCTAssertFalse(report.isComplete)
            guard case .differs(let difference)? = report.layers[.normal]?.outcome else { return XCTFail("\(String(describing: report.layers[.normal]))") }
            XCTAssertEqual(difference.disturbed, [f1])
            XCTAssertEqual(difference.missed, [])
            XCTAssertEqual(report.layers[.fn]?.outcome, .notStarted, "stops at the first surprise")
            XCTAssertEqual(S99Protocol.decodeKeymap(bytes: report.before[.normal]!)[f1], .key(hidUsage: 58), "what it was is still known")
        }
    }

    func testAKeyboardThatStoresNothingIsFoundOut() async throws {
        let keyboard = SimulatedKeyboard(.wired)
        keyboard.fault = { _, request in request.command == 9 ? .ignores : nil }
        let report = try await write([.normal: [caps: escape]], on: link.open(keyboard))
        XCTAssertEqual(report.layers[.normal]?.outcome, .differs({ var d = S99MatrixDifference(); d.missed = [caps]; return d }()))
    }

    func testALostConfirmationLeavesNoFalseClaims() async throws {
        let keyboard = SimulatedKeyboard(.wired)
        keyboard.fault = { _, request in request.command == 9 ? .silence(isStored: true) : nil }
        let report = try await write([.normal: [f1: escape]], on: link.open(keyboard))
        guard case .interrupted? = report.layers[.normal]?.outcome else { return XCTFail() }
        XCTAssertEqual(keyboard.writes.count, 3, "the same bytes to the same place, three times")
        XCTAssertEqual(report.layers[.normal]?.bytes, keyboard.normal, "and then it is looked up what arrived")
        XCTAssertEqual(keyboard.key(f1), escape)
    }

    func testSilenceAfterAnInterruptedWriteMeansUnknown() async throws {
        let keyboard = SimulatedKeyboard(.dongle24G)
        keyboard.fault = { keyboard, _ in keyboard.writes.count > 3 ? .silence(isStored: false) : nil }
        let report = try await write([.normal: [caps: escape], .fn: [f1: copy]], on: link.open(keyboard))
        guard case .interrupted? = report.layers[.normal]?.outcome else { return XCTFail() }
        XCTAssertNil(report.layers[.normal]?.bytes)
        XCTAssertEqual(report.layers[.fn]?.outcome, .notStarted)
        XCTAssertFalse(keyboard.writes.contains { $0.command == 39 })
    }

    func testRefusingBeforehandLeavesTheKeyboardAlone() async {
        struct NoBackup: Error {}
        let keyboard = SimulatedKeyboard(.wired), session = link.open(keyboard)
        let problem = await error { try await self.link.writeKeys(on: session, S99KeyWrite(keys: [.normal: [self.caps: self.escape]])) { _ in throw NoBackup() } }
        XCTAssertTrue(problem is NoBackup)
        XCTAssertTrue(keyboard.writes.isEmpty)
    }

    func testTheLastFnKeyStays() async {
        let keyboard = SimulatedKeyboard(.wired), session = link.open(keyboard)
        let problem = await error { try await self.write([.normal: [90: .disabled]], on: session) }
        XCTAssertEqual(problem as? S99KeyWriteError, .losesFn)
        XCTAssertTrue(keyboard.writes.isEmpty)
        let moved = await error { try await self.write([.normal: [90: .disabled, self.caps: .fnKey]], on: session) }
        XCTAssertNil(moved, "it may move elsewhere")
    }

    // MARK: - Settings and colours

    func testOnlyTheChangedSettingIsWritten() async throws {
        let keyboard = SimulatedKeyboard(.dongle24G)
        // Values this app does not know, and one changed on the keyboard since it was last read.
        keyboard.settings[1] = 77; keyboard.settings[13] = 9; keyboard.settings[22] = 200; keyboard.settings[40] = 5
        let known = keyboard.settings
        var (lighting, performance) = S99Protocol.decodeFunctionBuffer(known)
        lighting.enabled = false
        let changes = S99Protocol.functionChanges(known: known, lighting: lighting, performance: performance, lightBar: S99LightBarState(functionBuffer: known))
        XCTAssertEqual(changes, [28: 1])
        keyboard.settings[21] = 1
        let before = keyboard.settings
        let update = try await link.updateSettings(on: link.open(keyboard)) { _ in changes }
        XCTAssertTrue(update.isConfirmed)
        XCTAssertEqual(before.indices.filter { keyboard.settings[$0] != before[$0] }, [28])
        performance.lockWinKey = true
        XCTAssertEqual(S99Protocol.functionChanges(known: known, lighting: lighting, performance: performance), [21: 1, 28: 1])
    }

    func testSettingsThatAreNotKeptOrBreakOff() async throws {
        let stubborn = SimulatedKeyboard(.wired)
        stubborn.fault = { _, request in request.command == 6 ? .ignores : nil }
        let update = try await link.updateSettings(on: link.open(stubborn)) { _ in [28: 1] }
        XCTAssertFalse(update.isConfirmed)
        XCTAssertEqual(update.after, stubborn.settings)

        let half = SimulatedKeyboard(.wired)
        half.fault = { _, request in request.command == 6 && request.address == 24 ? .cannotSend : nil }
        let session = link.open(half)
        let problem = await error { try await self.link.updateSettings(on: session) { _ in [2: 1, 28: 1] } }
        XCTAssertEqual((problem as? S99WriteInterrupted)?.actual, half.settings)
        XCTAssertEqual([half.settings[2], half.settings[28]], [1, 0], "the first half is in, the second is not")
    }

    func testPaintingOneKeyKeepsTheOthersAsTheyAreNow() async throws {
        let keyboard = SimulatedKeyboard(.wired)
        let red = S99RGBColor(r: 255, g: 0, b: 0), green = S99RGBColor(r: 0, g: 255, b: 0)
        let session = link.open(keyboard)
        _ = try await link.readMatrix(.customLighting, on: session)
        keyboard.colours = S99Protocol.applyCustomKeyColor(baseBytes: keyboard.colours, keyIndex: 5, color: green)
        let update = try await link.updateColours(on: session, [6: red])
        XCTAssertTrue(update.difference.isEmpty)
        XCTAssertEqual([keyboard.colour(5), keyboard.colour(6)], [green, red])
    }

    func testColoursAreComparedByteByByte() async throws {
        // For a key these two would mean the same.
        let keyboard = SimulatedKeyboard(.wired)
        keyboard.afterStoring = { keyboard, _ in keyboard.colours[6 * 3 + 2] = 0 }
        let update = try await link.updateColours(on: link.open(keyboard), [6: S99RGBColor(r: 20, g: 1, b: 255)])
        XCTAssertEqual(update.difference.missed, [6])
    }

    // MARK: - Macros

    private func macro(_ name: String, _ steps: [(UInt8, Bool)]) -> S99MacroDefinition {
        S99MacroDefinition(name: name, events: steps.map { S99MacroEvent(isKeyDown: $0.1, hidKeyCode: $0.0, keyLabel: "") })
    }

    func testUnfinishedMacrosAreNotSent() async {
        let good = macro("好", [(4, true), (4, false)])
        XCTAssertEqual(S99Protocol.problems(in: [good]), [])
        XCTAssertEqual(S99Protocol.problems(in: [macro("空", []), good]), [.empty("空")])
        XCTAssertEqual(S99Protocol.problems(in: [macro("半", [(4, true), (5, true), (5, false)])]), [.neverReleased("半", step: 1, key: "A")])
        XCTAssertEqual(S99Protocol.problems(in: [macro("起", [(4, false), (5, true), (5, false)])]), [], "a key held while recording began does no harm")
        let long = macro("长", (0..<32).flatMap { _ in [(UInt8(4), true), (UInt8(4), false)] })
        XCTAssertEqual(S99Protocol.problems(in: [long]), [.tooLong("长", 64)])

        let keyboard = SimulatedKeyboard(.wired), session = link.open(keyboard)
        let problem = await error { try await self.write([:], macros: [good, self.macro("空", [])], on: session) }
        XCTAssertEqual(problem as? S99MacroProblem, .empty("空"))
        XCTAssertTrue(keyboard.writes.isEmpty)
    }

    func testTooManyMacrosAreRefusedInsteadOfCutShort() throws {
        let full = macro("满", (0..<31).flatMap { _ in [(UInt8(4), true), (UInt8(4), false)] })
        XCTAssertEqual(S99Protocol.problems(in: Array(repeating: full, count: 256)), [])
        XCTAssertEqual(try S99Protocol.buildMacroWriteRequests(macros: Array(repeating: full, count: 256), isDongle: true).last.map { Int($0[5]) | Int($0[6]) << 8 }, 65016)
        XCTAssertEqual(S99Protocol.problems(in: Array(repeating: full, count: 257)), [.tooMany(257)])
        XCTAssertThrowsError(try S99Protocol.buildMacroWriteRequests(macros: Array(repeating: full, count: 259), isDongle: false))
    }

    func testAKeyGetsNoMacroWithoutTheTableItBelongsTo() async {
        let keyboard = SimulatedKeyboard(.wired), session = link.open(keyboard)
        let play = S99KeyTuple.macro(index: 0, mode: .repeatCount)
        let alone = await error { try await self.write([.normal: [13: play]], on: session) }
        XCTAssertEqual(alone as? S99KeyWriteError, .macroWithoutTable)
        // One the list does not have, on a key nobody mentioned.
        keyboard.setKey(20, .macro(index: 3, mode: .holdLoop), on: .fn)
        let missing = await error { try await self.write([.normal: [13: play]], macros: [self.macro("a", [(4, true), (4, false)])], on: session) }
        XCTAssertEqual(missing as? S99KeyWriteError, .macroMissing)
        XCTAssertTrue(keyboard.writes.isEmpty)
    }

    func testMacrosThatBreakOffLeaveTheKeysAlone() async throws {
        let keyboard = SimulatedKeyboard(.dongle24G)
        keyboard.fault = { _, request in request.command == 21 && request.address > 0 ? .silence(isStored: false) : nil }
        let report = try await write([.normal: [13: .macro(index: 0, mode: .repeatCount)]], macros: [macro("a", [(4, true), (4, false)])], on: link.open(keyboard))
        guard case .interrupted = report.macros else { return XCTFail() }
        XCTAssertEqual(report.layers[.normal]?.outcome, .notStarted)
        XCTAssertEqual(Set(keyboard.writes.map(\.command)), [21])
    }

    func testTheLogDoesNotSpellOutMacros() async throws {
        let keyboard = SimulatedKeyboard(.wired)
        let lines = Lines()
        link.onLog = { lines.add($0.hexPayload) }
        _ = try await write([:], macros: [macro("密码", [(0x1E, true), (0x1E, false)])], on: link.open(keyboard))
        XCTAssertTrue(lines.all.contains { $0.contains("宏内容不显示") })
        XCTAssertFalse(lines.all.contains { $0.contains("8A 1E") })
    }

    private final class Lines: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        func add(_ line: String) { lock.lock(); lines.append(line); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return lines }
    }

    // MARK: - Diagnostics

    func testOnlyCompleteReadsCanBeTypedIn() async throws {
        XCTAssertEqual(try S99Protocol.diagnosticRequest(hex: "00 00 05 18 18 00 00"), S99Protocol.getFunctionInfoRequests()[1])
        XCTAssertEqual(try S99Protocol.diagnosticRequest(hex: "04 00 00 05 18 18 00 00"), S99Protocol.getFunctionInfoRequests()[1])
        XCTAssertEqual(try S99Protocol.diagnosticRequest(hex: "0x00,0x00,0x1A,0x06,0x00,0x00,0x00"), S99Protocol.getBatteryRequest())
        for bad in [
            "", "00 00 06 18 00 00 00 01", "00 00 0D 00 00 00 00", "00 00 09 18 00 00 00", "00 00 15 18 00 00 00", "00 00 63 18 00 00 00", // writes, and one unknown
            "00 00 05 18 18 00", "00 00 05 18 18 00 0", "00 00 05 18 zz 00 00", "00 00 05 00 00 00 00", "00 00 05 40 00 00 00", String(repeating: "00 ", count: 64)
        ] { XCTAssertThrowsError(try S99Protocol.diagnosticRequest(hex: bad), bad) }
        let keyboard = SimulatedKeyboard(.wired), session = link.open(keyboard)
        let answer = try await link.diagnosticRead(on: session, hex: "00 00 1A 06 00 00 00")
        XCTAssertEqual(answer, "cmd=26 len=6 addr=0 data=50 00 00 00 00 00")
    }

    // MARK: - Which keyboard

    // MARK: - Reports for a connection that is over

    /// Hands a report over the way IOKit does, knowing nothing but the address it was given.
    private func deliver(_ bytes: [UInt8], to context: UnsafeMutableRawPointer, id: UInt8 = S99Protocol.reportID) {
        var bytes = bytes
        S99ReportInbox.receive(context, kIOReturnSuccess, nil, kIOHIDReportTypeInput, UInt32(id), &bytes, bytes.count)
    }

    func testALateReportFindsNobody() {
        var got: [[UInt8]] = []
        var addresses: [UnsafeMutableRawPointer] = []
        weak var kept: S99ReportInbox?
        for round in 0..<50 {
            autoreleasepool {
                let inbox = S99ReportInbox(capacity: 64)
                kept = inbox
                addresses.append(inbox.context)
                inbox.onReport = { got.append($0) }
                deliver([UInt8(round)], to: inbox.context)
                deliver([99], to: inbox.context, id: 1)
                inbox.close()
            }
            XCTAssertNotNil(kept, "IOKit still has the address, so it has to stay good")
        }
        XCTAssertEqual(got, (0..<50).map { [UInt8($0)] })
        for address in addresses { deliver([7], to: address) }
        XCTAssertEqual(got.count, 50, "a closed inbox passes nothing on")
        XCTAssertEqual(Set(addresses).count, 50, "no address is used twice")
    }

    func testAClosedInboxTakesNoListener() {
        let inbox = S99ReportInbox(capacity: 64)
        inbox.close()
        inbox.onReport = { _ in XCTFail("the connection is over") }
        XCTAssertNil(inbox.onReport)
        deliver([1], to: inbox.context)
    }

    private func device(_ name: String, _ product: Int, _ mode: S99ConnectionMode, control: Bool = true, location: Int = 1, size: Int = 64) -> S99DetectedDevice {
        S99DetectedDevice(
            id: UUID().uuidString, productName: name, vendorID: 0x320F, productID: product, transport: mode == .bluetoothLE ? "Bluetooth Low Energy" : "USB", mode: mode,
            hasVendorCollection: control, maxInputReportSize: size, maxOutputReportSize: size, locationID: location
        )
    }

    func testOnlyAnS99IsOpened() {
        let dongle = device("VGN S99 2.4G Dongle", 0x5088, .dongle24G), wired = device("VGN S99", 0x5055, .wired, location: 2)
        let bluetooth = device("VGN S99-2", 0x1111, .bluetoothLE, control: false)
        XCTAssertEqual(S99Connection.choose(from: [device("VGN S99 2.4G Dongle", 0x5088, .dongle24G, control: false, size: 8), dongle]).control, dongle)
        XCTAssertEqual(S99Connection.choose(from: [dongle, wired]).control, wired)
        XCTAssertEqual(S99Connection.choose(from: [dongle, bluetooth, wired]).control, wired)
        XCTAssertNil(S99Connection.choose(from: [dongle, bluetooth]).control)
        XCTAssertEqual(S99Connection.choose(from: [dongle, bluetooth]).connection, S99Connection(mode: .bluetoothLE, productName: "VGN S99-2"))

        // The same product numbers, but another layout.
        for other in [device("VGN V98pro V2", 0x5055, .wired), device("VGN N75 PRO 2.4G Dongle", 0x5088, .dongle24G), device("VGN S99", 0x1234, .disconnected)] {
            let choice = S99Connection.choose(from: [other])
            XCTAssertNil(choice.control, other.productName)
            XCTAssertEqual(choice.connection.mode, .disconnected)
        }
        XCTAssertEqual(S99Connection.choose(from: [device("VGN V98pro V2", 0x5055, .wired)]).connection.problem, .otherKeyboard("VGN V98pro V2"))

        let two = S99Connection.choose(from: [wired, device("VGN S99", 0x5055, .wired, location: 3)])
        XCTAssertNil(two.control)
        XCTAssertEqual(two.connection.problem, .severalKeyboards)
        XCTAssertNil(S99Connection.choose(from: [device("VGN S99", 0x5055, .wired, size: 8)]).control, "reports too small to be the control interface")
    }
}
