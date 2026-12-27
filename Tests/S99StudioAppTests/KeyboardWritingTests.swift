import XCTest
import SimulatedKeyboard
import S99Core
@testable import S99StudioApp

/// The app with a simulated keyboard at the other end: what the user is told, what stays pending and what is written
/// when something goes wrong or happens in between.
@MainActor
final class KeyboardWritingTests: XCTestCase {
    private let caps = 48, f1 = 1, f2 = 2, insert = 13
    private let escape = S99KeyTuple.key(hidUsage: 41), copy = S99KeyTuple.normalKey(hidUsage: 6, modifiers: 0x08), mute = S99KeyTuple.consumerMedia(usage16: 0xE2)
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func model(pace: Double = 0) -> AppViewModel {
        let vm = AppViewModel(
            link: S99KeyboardLink(timing: S99Timing(answer: 0.015, pace: pace)), store: ProfileStore(directory: folder), mayListen: { true }, usesHardware: false
        )
        vm.persisted.macros = [macro("一", 4), macro("二", 5)]
        return vm
    }

    private func macro(_ name: String, _ usage: UInt8) -> S99MacroDefinition {
        S99MacroDefinition(name: name, events: [.init(isKeyDown: true, hidKeyCode: usage, keyLabel: ""), .init(isKeyDown: false, hidKeyCode: usage, keyLabel: "")])
    }

    /// Plugs a keyboard in, as the HID manager would report it.
    @discardableResult
    private func plug(_ keyboard: SimulatedKeyboard, into vm: AppViewModel) -> Task<Void, Never>? {
        let session = vm.link.open(keyboard)
        return vm.connectionChanged([keyboard.device], S99Connection(mode: keyboard.device.mode, productName: keyboard.device.productName, session: session))
    }

    private func connected(_ keyboard: SimulatedKeyboard, pace: Double = 0) async -> AppViewModel {
        let vm = model(pace: pace)
        await plug(keyboard, into: vm)?.value
        XCTAssertTrue(vm.deviceState.isSyncedWithHardware)
        keyboard.forgetRequests()
        return vm
    }

    private func until(_ what: String, _ isTrue: () -> Bool) async {
        for _ in 0..<400 where !isTrue() { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(isTrue(), what)
    }

    // MARK: - Keys

    func testWritingKeys() async {
        for mode in [S99ConnectionMode.wired, .dongle24G] {
            let keyboard = SimulatedKeyboard(mode), vm = await connected(keyboard), before = keyboard.normal
            vm.stageKey(layer: .normal, index: caps, value: escape)
            await vm.writeKeymap()
            XCTAssertEqual(keyboard.changedKeys(since: before), [caps])
            XCTAssertTrue(vm.draft.isEmpty)
            XCTAssertEqual(vm.toastMessage, "已写入键盘")
            XCTAssertNil(vm.notice)
        }
    }

    func testAnIncompleteReadingWritesNothingAndKeepsTheChange() async {
        for (mode, length) in [(S99ConnectionMode.wired, 3), (.dongle24G, 3)] {
            let keyboard = SimulatedKeyboard(mode), vm = await connected(keyboard), before = keyboard.normal
            vm.stageKey(layer: .normal, index: caps, value: escape)
            keyboard.fault = { _, request in request.command == 8 && request.address == 0 ? .short(length) : nil }
            await vm.writeKeymap()
            XCTAssertTrue(keyboard.writes.isEmpty)
            XCTAssertEqual(keyboard.normal, before)
            XCTAssertTrue(vm.toastIsError)
            XCTAssertEqual(vm.draft[.normal, caps], escape)
        }
    }

    func testShortSettingsAreNotTakenForRead() async {
        let keyboard = SimulatedKeyboard(.dongle24G), vm = model()
        keyboard.fault = { _, request in request.command == 5 ? .short(3) : nil }
        await plug(keyboard, into: vm)?.value
        XCTAssertFalse(vm.canWriteSettings)
        XCTAssertFalse(vm.deviceState.isSyncedWithHardware)
        await vm.toggleBacklightQuick()
        XCTAssertTrue(keyboard.writes.isEmpty)
    }

    func testANeighbourThatChangedIsReportedAndNotCalledASuccess() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard)
        vm.stageKey(layer: .normal, index: caps, value: escape)
        keyboard.afterStoring = { keyboard, _ in keyboard.setKey(1, .disabled) }
        await vm.writeKeymap()
        XCTAssertTrue(vm.notice?.text.contains("没有改过的 F1 也变了") ?? false, vm.notice?.text ?? "nothing said")
        XCTAssertNotEqual(vm.toastMessage, "已写入键盘")
        XCTAssertEqual(vm.hardwareValue(layer: .normal, index: f1), .disabled, "shows what is really there")
        // The way back: the state before, from the backup.
        guard let backup = vm.keymapBackups.first else { return XCTFail("no backup") }
        XCTAssertEqual(S99Protocol.decodeKeymap(bytes: backup.normal)[f1], .key(hidUsage: 58))
        keyboard.afterStoring = nil
        vm.stageBackup(backup)
        await vm.writeKeymap()
        XCTAssertEqual(keyboard.normal, backup.normal)
    }

    func testOneLayerWrittenTheOtherNot() async {
        let keyboard = SimulatedKeyboard(.dongle24G), vm = await connected(keyboard)
        vm.stageKey(layer: .normal, index: caps, value: escape)
        vm.stageKey(layer: .fn, index: f1, value: mute)
        keyboard.fault = { _, request in request.command == 39 && request.address == 24 ? .silence(isStored: false) : nil }
        await vm.writeKeymap()
        XCTAssertNil(vm.draft[.normal, caps])
        XCTAssertEqual(keyboard.key(caps), escape)
        XCTAssertTrue(vm.notice?.text.contains("主层：已写入并核对") ?? false, vm.notice?.text ?? "nothing said")
        XCTAssertTrue(vm.notice?.text.contains("Fn 层：写到一半断了") ?? false, vm.notice?.text ?? "nothing said")
        // F1 lies in the first part, which did arrive, and reading again has shown that.
        XCTAssertNil(vm.draft[.fn, f1])
        XCTAssertEqual(vm.hardwareValue(layer: .fn, index: f1), mute)
    }

    func testAWriteThatFellSilentLeavesTheLayerUnknown() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard)
        vm.stageKey(layer: .normal, index: f1, value: escape)
        keyboard.fault = { keyboard, _ in keyboard.writes.isEmpty ? nil : .silence(isStored: true) }
        await vm.writeKeymap()
        XCTAssertTrue(vm.notice?.text.contains("不确定写进去多少") ?? false, vm.notice?.text ?? "nothing said")
        XCTAssertFalse(vm.deviceState.loaded.contains(.normalLayer))
        XCTAssertFalse(vm.knowsTriggers)
        XCTAssertEqual(vm.draft[.normal, f1], escape)
        // Read again, it turns out to be there already.
        keyboard.fault = nil
        await vm.syncFromHardware()
        XCTAssertTrue(vm.draft.isEmpty)
    }

    func testChangesMadeWhileWritingWaitForTheNextTime() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard, pace: 0.2)
        vm.stageKey(layer: .normal, index: caps, value: escape)
        vm.stageKey(layer: .normal, index: f2, value: .macro(index: 0, mode: .repeatCount))
        let writing = Task { await vm.writeKeymap() }
        await until("reads first") { !keyboard.requests.isEmpty }
        vm.stageKey(layer: .normal, index: caps, value: copy)
        vm.stageKey(layer: .fn, index: f1, value: mute)
        vm.discardKeymapEdits() // not now
        vm.undoKeymapEdit()
        await writing.value
        XCTAssertEqual(keyboard.key(caps), escape, "what was asked for, not what came later")
        XCTAssertEqual(keyboard.key(f1, on: .fn), .disabled)
        XCTAssertEqual(vm.draft[.normal, caps], copy)
        XCTAssertEqual(vm.draft[.fn, f1], mute)
        XCTAssertTrue(vm.draft.canUndo)
        await vm.writeKeymap()
        XCTAssertEqual(keyboard.key(caps), copy)
        XCTAssertEqual(keyboard.key(f1, on: .fn), mute)
    }

    func testTheFnKeyCannotBeLost() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard)
        vm.stageKey(layer: .normal, index: 90, value: .disabled)
        XCTAssertTrue(vm.draft.isEmpty)
        vm.stageKey(layer: .normal, index: caps, value: .fnKey)
        vm.stageKey(layer: .normal, index: 90, value: .disabled)
        XCTAssertEqual(vm.draft.count, 2, "there is another one now")
        // Without the other one it is refused at the latest when writing.
        vm.withdrawKey(layer: .normal, index: caps)
        await vm.writeKeymap()
        XCTAssertTrue(keyboard.writes.isEmpty)
        XCTAssertEqual(keyboard.key(90), .fnKey)
    }

    // MARK: - Another keyboard

    func testAnotherKeyboardOnTheSameKindOfConnectionIsReadAnew() async {
        let a = SimulatedKeyboard(.wired), b = SimulatedKeyboard(.wired), vm = await connected(a)
        b.setKey(34, mute)
        b.settings[28] = 1
        let reading = plug(b, into: vm)
        XCTAssertFalse(vm.canWriteSettings, "what was read belongs to the other one")
        XCTAssertNil(vm.deviceState.batteryPercent)
        XCTAssertFalse(vm.deviceState.loaded.contains(.normalLayer))
        await reading?.value
        XCTAssertEqual(vm.hardwareValue(layer: .normal, index: 34), mute)
        XCTAssertFalse(vm.deviceState.lighting.enabled)
        XCTAssertTrue(b.writes.isEmpty)
    }

    func testSwitchingInTheMiddleOfWriting() async {
        let a = SimulatedKeyboard(.wired), b = SimulatedKeyboard(.wired), vm = await connected(a)
        b.setKey(34, mute)
        let untouched = b.normal
        vm.stageKey(layer: .normal, index: caps, value: escape)
        a.fault = { keyboard, request in
            if request.command == 9, request.address == 56 { DispatchQueue.main.sync { MainActor.assumeIsolated { _ = self.plug(b, into: vm) } } }
            return nil
        }
        await vm.writeKeymap()
        await until("the new one is read") { vm.deviceState.isSyncedWithHardware }
        XCTAssertTrue(b.writes.isEmpty)
        XCTAssertEqual(b.normal, untouched)
        XCTAssertNotNil(vm.notice)
        XCTAssertEqual(vm.draft[.normal, caps], escape, "kept, but not written to the other one by itself")
        XCTAssertEqual(vm.hardwareValue(layer: .normal, index: 34), mute)
    }

    func testWhatCannotBeReachedIsSaid() async {
        let vm = model()
        vm.connectionChanged([], S99Connection(mode: .wired, problem: .severalKeyboards))
        XCTAssertFalse(vm.isReachable)
        XCTAssertTrue(vm.statusMessage.contains("不止一把"))
        vm.stageKey(layer: .normal, index: caps, value: escape)
        XCTAssertFalse(vm.canWriteKeymap)
        vm.connectionChanged([], S99Connection(mode: .wired, problem: .cannotOpen(-536870201)))
        XCTAssertFalse(vm.canWriteKeymap)
        vm.connectionChanged([], S99Connection(problem: .otherKeyboard("VGN V98pro")))
        XCTAssertTrue(vm.statusMessage.contains("VGN V98pro"))
    }

    // MARK: - Backups

    func testEveryWriteIsPrecededByABackup() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard), factory = keyboard.normal
        vm.stageKey(layer: .normal, index: caps, value: escape)
        await vm.writeKeymap()
        let second = keyboard.normal
        vm.stageKey(layer: .normal, index: f1, value: copy)
        await vm.writeKeymap()
        XCTAssertEqual(vm.keymapBackups.map(\.normal), [second, factory])
        XCTAssertEqual(vm.keymapBackups.first?.connection, .wired)
    }

    func testWithoutABackupNothingIsWritten() async throws {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard)
        vm.stageKey(layer: .normal, index: caps, value: escape)
        await vm.writeKeymap()
        let backups = folder.appendingPathComponent("KeymapBackups")
        try FileManager.default.removeItem(at: backups)
        try Data().write(to: backups)
        keyboard.forgetRequests()
        vm.stageKey(layer: .normal, index: f1, value: copy)
        await vm.writeKeymap()
        XCTAssertTrue(keyboard.writes.isEmpty)
        XCTAssertTrue(vm.toastMessage?.contains("没能先备份") ?? false, vm.toastMessage ?? "")
        XCTAssertEqual(vm.draft[.normal, f1], copy)
        await vm.factoryResetKeyboard()
        XCTAssertTrue(keyboard.writes.isEmpty, "nor is it erased")
    }

    func testABackupBroughtInBeforeReadingKeepsAllOfIt() async {
        let vm = model(), keyboard = SimulatedKeyboard(.wired)
        // The keyboard has something else on Caps Lock; the backup has the factory value, which is also what is shown until it is read.
        keyboard.setKey(caps, escape)
        vm.stageBackup(S99KeymapBackup(normal: S99LayoutData.defaultNormalBytes, fn: [UInt8](repeating: 0, count: 384)))
        XCTAssertGreaterThan(vm.draft.count, 90)
        await plug(keyboard, into: vm)?.value
        XCTAssertEqual(vm.draft.count, 1)
        await vm.writeKeymap()
        XCTAssertEqual(keyboard.normal, S99LayoutData.defaultNormalBytes)
    }

    // MARK: - Macros

    /// Macro 1 on Insert, macro 2 on F1, everything written.
    private func withMacros(_ mode: S99ConnectionMode = .wired) async -> (SimulatedKeyboard, AppViewModel) {
        let keyboard = SimulatedKeyboard(mode), vm = await connected(keyboard)
        vm.setTrigger(ofMacroAt: 0, key: insert, mode: .repeatCount, repeatCount: 1)
        vm.setTrigger(ofMacroAt: 1, key: f1, mode: .holdLoop, repeatCount: 1)
        await vm.writeMacros()
        XCTAssertEqual([keyboard.key(insert).macroTrigger?.index, keyboard.key(f1).macroTrigger?.index], [0, 1])
        XCTAssertTrue(vm.draft.isEmpty)
        XCTAssertNil(vm.notice)
        XCTAssertTrue(vm.toastMessage?.contains("读不回来") ?? false)
        keyboard.forgetRequests()
        return (keyboard, vm)
    }

    func testTheKeymapPageDoesNotWriteTriggersWithoutTheirMacros() async {
        let (keyboard, vm) = await withMacros()
        let table = keyboard.macros
        vm.removeMacro(at: 0)
        vm.stageKey(layer: .normal, index: caps, value: escape)
        XCTAssertEqual(vm.macroEditCount, 1)
        await vm.writeKeymap()
        XCTAssertEqual(keyboard.key(caps), escape)
        XCTAssertEqual(keyboard.key(f1).macroTrigger?.index, 1, "still its macro in the old table")
        XCTAssertEqual(keyboard.macros, table)
        XCTAssertEqual(vm.draft.edits(on: .normal), [f1: .macro(index: 0, mode: .holdLoop)])
        XCTAssertFalse(vm.canWriteKeymap)
        await vm.writeMacros()
        XCTAssertEqual(keyboard.key(f1).macroTrigger?.index, 0)
        XCTAssertEqual(Array(keyboard.macros.suffix(4)), [UInt8(25), 0, 10, 5], "macro 2 is the only one left")
        XCTAssertTrue(vm.draft.isEmpty)
    }

    func testUndoDoesNotBringBackTriggersOfAnotherList() async {
        let (_, vm) = await withMacros()
        vm.stageKey(layer: .normal, index: caps, value: escape)
        vm.removeMacro(at: 0)
        vm.undoKeymapEdit()
        XCTAssertNil(vm.draft[.normal, caps])
        XCTAssertEqual(vm.triggers(ofMacroAt: 0).map(\.key), [f1])
        XCTAssertFalse(vm.draft.canUndo)
    }

    func testTheQuestionNamesEveryKeyThatWillChange() async {
        let (keyboard, vm) = await withMacros()
        vm.stageKey(layer: .normal, index: insert, value: copy)
        keyboard.setKey(7, .macro(index: 5, mode: .holdLoop), on: .fn)
        await vm.syncFromHardware()
        let plan = MacroWritePlan(vm: vm)
        XCTAssertEqual(plan.write.keys, [.normal: [insert: copy], .fn: [7: .disabled]])
        XCTAssertTrue(plan.summary.contains("Insert 不再播放宏，改为"), plan.summary)
        XCTAssertTrue(plan.summary.contains("Fn + F7 不再播放宏，改为自带功能"), plan.summary)
        XCTAssertTrue(plan.summary.contains("1 个触发键"), plan.summary)
        await vm.writeMacros(plan)
        XCTAssertEqual(keyboard.key(insert), copy)
        XCTAssertEqual(keyboard.key(7, on: .fn), .disabled)
        XCTAssertEqual(keyboard.key(f1).macroTrigger?.index, 1)
    }

    func testMacrosAreNotWrittenBlind() async {
        let keyboard = SimulatedKeyboard(.wired), vm = model()
        keyboard.fault = { _, request in request.command == 38 ? .silence(isStored: false) : nil }
        await plug(keyboard, into: vm)?.value
        XCTAssertFalse(vm.knowsTriggers)
        await vm.writeMacros()
        XCTAssertTrue(keyboard.writes.isEmpty)
        XCTAssertTrue(vm.toastIsError)
    }

    func testTriggersThatChangedSinceTheQuestionStopTheWriting() async {
        let (keyboard, vm) = await withMacros()
        let plan = MacroWritePlan(vm: vm)
        keyboard.setKey(f2, .macro(index: 0, mode: .holdLoop)) // from another program
        await vm.writeMacros(plan)
        XCTAssertTrue(keyboard.writes.isEmpty)
        XCTAssertEqual(vm.toastMessage, S99KeyWriteError.keymapChanged.errorDescription)
    }

    func testUnfinishedMacrosStayOnTheMac() async {
        let (keyboard, vm) = await withMacros()
        vm.persisted.macros[1].events.removeLast()
        XCTAssertEqual(vm.macroProblems, ["「二」第 1 步按下的 B 一直没有松开"])
        await vm.writeMacros()
        XCTAssertTrue(keyboard.writes.isEmpty)
    }

    func testMacrosSentButTriggersNot() async {
        let (keyboard, vm) = await withMacros()
        vm.removeMacro(at: 0)
        keyboard.fault = { _, request in request.command == 9 ? .cannotSend : nil }
        await vm.writeMacros()
        XCTAssertTrue(vm.notice?.text.contains("宏已经发到键盘，但触发键没有全部写好") ?? false, vm.notice?.text ?? "nothing said")
        XCTAssertEqual(vm.draft[.normal, f1]?.macroTrigger?.index, 0, "still to be written")
        keyboard.fault = nil
        await vm.writeMacros()
        XCTAssertEqual(keyboard.key(f1).macroTrigger?.index, 0)
    }

    func testTheLastMacroRemoved() async {
        let (keyboard, vm) = await withMacros()
        vm.removeMacro(at: 0)
        vm.removeMacro(at: 0)
        XCTAssertTrue(MacroWritePlan(vm: vm).summary.contains("旧的宏还留在键盘里"))
        XCTAssertTrue(vm.hasPendingTriggers)
        await vm.writeMacros()
        XCTAssertEqual(keyboard.normal, S99LayoutData.defaultNormalBytes)
        XCTAssertFalse(keyboard.writes.contains { $0.command == 21 })
    }

    func testABackupWithMacrosThatAreGone() async {
        let (keyboard, vm) = await withMacros()
        let backup = S99KeymapBackup(normal: keyboard.normal, fn: keyboard.fn)
        vm.removeMacro(at: 1)
        await vm.writeMacros()
        vm.stageBackup(backup)
        XCTAssertNil(vm.draft[.normal, f1], "macro 2 is not in the list")
        XCTAssertTrue(vm.toastMessage?.contains("1 个宏触发键没有恢复") ?? false, vm.toastMessage ?? "")
    }

    // MARK: - Settings

    func testSwitchingTheBacklightLeavesTheRestAlone() async {
        let keyboard = SimulatedKeyboard(.dongle24G), vm = await connected(keyboard)
        keyboard.settings[21] = 1 // the Win key locked on the keyboard, not noticed here yet
        let before = keyboard.settings
        await vm.toggleBacklightQuick()
        XCTAssertEqual(before.indices.filter { keyboard.settings[$0] != before[$0] }, [28])
        XCTAssertTrue(vm.deviceState.performance.lockWinKey, "and now it is")
        XCTAssertFalse(vm.deviceState.lighting.enabled)
    }

    func testManyChangesInARowGoOutTogether() async {
        let keyboard = SimulatedKeyboard(.dongle24G), vm = await connected(keyboard, pace: 0.2)
        var last: Task<Bool, Never>?
        for level in [3, 2, 1, 0, 1, 2] {
            vm.deviceState.lighting.brightness = level
            last = Task { await vm.applyFunctionSettings() }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        let isDone = await last?.value
        XCTAssertEqual(isDone, true)
        XCTAssertEqual(keyboard.settings[2], 2)
        XCTAssertEqual(vm.deviceState.lighting.brightness, 2)
        XCTAssertLessThanOrEqual(keyboard.writes.count, 6, "\(keyboard.writes.count / 2) times for six changes")
    }

    func testASettingTheKeyboardRefusesIsShownAsItIs() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard)
        keyboard.fault = { _, request in request.command == 6 ? .ignores : nil }
        await vm.toggleBacklightQuick()
        XCTAssertTrue(vm.deviceState.lighting.enabled)
        XCTAssertTrue(vm.toastMessage?.contains("没有接受") ?? false)
    }

    func testSettingsAfterHalfAWrite() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard)
        keyboard.fault = { _, request in request.command == 6 && request.address == 24 ? .cannotSend : nil }
        vm.deviceState.lighting.brightness = 1
        vm.deviceState.lighting.enabled = false
        await vm.applyFunctionSettings()
        XCTAssertEqual(vm.deviceState.lighting.brightness, 1, "the first half did arrive")
        XCTAssertTrue(vm.deviceState.lighting.enabled)
        XCTAssertEqual(vm.deviceState.rawFunctionBuffer, keyboard.settings)

        keyboard.fault = { keyboard, request in request.command == 6 || keyboard.writes.count > 4 ? .silence(isStored: false) : nil }
        await vm.toggleBacklightQuick()
        XCTAssertFalse(vm.canWriteSettings, "unknown until it has been read again")
        keyboard.fault = nil
        await vm.syncFromHardware()
        XCTAssertTrue(vm.canWriteSettings)
    }

    func testLookingAtTheKeyboardKeepsWhatIsBeingChanged() async {
        let keyboard = SimulatedKeyboard(.dongle24G), vm = await connected(keyboard)
        vm.deviceState.lighting.brightness = 1 // a slider still being dragged
        keyboard.settings[21] = 1
        await vm.adoptChangesMadeOnTheKeyboard()
        XCTAssertTrue(vm.deviceState.performance.lockWinKey)
        XCTAssertEqual(vm.deviceState.lighting.brightness, 1)
        await vm.applyFunctionSettings()
        XCTAssertEqual([keyboard.settings[2], keyboard.settings[21]], [1, 1])
    }

    // MARK: - Painting

    private let red = S99RGBColor(r: 255, g: 0, b: 0), green = S99RGBColor(r: 0, g: 255, b: 0)

    func testPaintingAndThenChoosingAnotherEffect() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard, pace: 0.1)
        vm.paintKey(6, color: red)
        XCTAssertEqual(vm.deviceState.lighting.mode, .customPerKey)
        vm.deviceState.lighting.mode = .wave
        await vm.applyFunctionSettings()
        await until("the colour is written") { keyboard.colour(6) == self.red }
        await until("and done") { !vm.isWriting }
        XCTAssertEqual(keyboard.settings[1], S99LightingMode.wave.rawValue)
        XCTAssertEqual(vm.deviceState.lighting.mode, .wave)
    }

    func testPaintingKeepsColoursChangedElsewhere() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard)
        keyboard.colours = S99Protocol.applyCustomKeyColor(baseBytes: keyboard.colours, keyIndex: 5, color: green)
        vm.paintKey(6, color: red)
        await until("written") { !vm.isWriting }
        XCTAssertEqual([keyboard.colour(5), keyboard.colour(6)], [green, red])
        XCTAssertEqual(vm.deviceState.lighting.customPerKeyColors[5], green)
        XCTAssertEqual(keyboard.settings[1], S99LightingMode.customPerKey.rawValue)
    }

    func testColoursStayOutWhenTheEffectIsRefused() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard)
        keyboard.fault = { _, request in request.command == 6 ? .ignores : nil }
        vm.paintKey(6, color: red)
        await until("given up") { !vm.isWriting }
        XCTAssertFalse(keyboard.writes.contains { $0.command == 11 })
        XCTAssertEqual(vm.deviceState.lighting.customPerKeyColors[6], .black)
    }

    func testAPaintedKeyIsNotCarriedOverToAnotherKeyboard() async {
        let a = SimulatedKeyboard(.wired), b = SimulatedKeyboard(.wired), vm = await connected(a, pace: 0.1)
        vm.paintKey(6, color: red)
        await plug(b, into: vm)?.value
        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertTrue(a.writes.isEmpty && b.writes.isEmpty)
        XCTAssertEqual(vm.deviceState.lighting.customPerKeyColors[6], .black)
    }

    func testQuittingFinishesWhatIsUnderWay() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard, pace: 0.3)
        vm.paintKey(6, color: red)
        XCTAssertTrue(vm.isWriting)
        await vm.finishWriting()
        XCTAssertEqual(keyboard.colour(6), red)
        XCTAssertFalse(vm.isWriting)
    }

    // MARK: - The cable signal

    func testTheSignalGivesWayToTheUser() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard, pace: 0.05)
        let before = vm.deviceState.lightBar
        vm.persisted.signalsCable = true
        let signal = Task { await vm.signalCableIfWanted() }
        await until("yellow") { keyboard.settings[32] == 2 && !vm.isWriting }
        vm.deviceState.lightBar.brightness = 2
        await vm.applyFunctionSettings()
        await signal.value
        let after = S99LightBarState(functionBuffer: keyboard.settings)
        XCTAssertEqual(after.brightness, 2)
        XCTAssertEqual(after.rawMode, before.rawMode)
        XCTAssertEqual(after.rawColor, before.rawColor)
        XCTAssertEqual(after.rainbow, before.rainbow)
        XCTAssertNil(vm.persisted.lightBarBeforeSignal)
    }

    func testALeftOverSignalIsOnlyEndedWhereItStillShows() async {
        let keyboard = SimulatedKeyboard(.dongle24G), vm = model()
        var before = S99LightBarState()
        before.rawMode = 1
        vm.persisted.lightBarBeforeSignal = before
        let settings = keyboard.settings
        await plug(keyboard, into: vm)?.value
        XCTAssertEqual(keyboard.settings, settings, "another look, so not the signal")

        let shining = SimulatedKeyboard(.dongle24G)
        for (offset, byte) in S99LightBarState.cableSignal(from: before).changes(from: shining.settings) { shining.settings[offset] = byte }
        vm.persisted.lightBarBeforeSignal = before
        await plug(shining, into: vm)?.value
        XCTAssertEqual(S99LightBarState(functionBuffer: shining.settings), before)
        XCTAssertNil(vm.persisted.lightBarBeforeSignal)
    }

    // MARK: - Factory reset

    func testResetIsConfirmedByReading() async {
        let keyboard = SimulatedKeyboard(.wired)
        keyboard.setKey(caps, escape)
        let vm = await connected(keyboard)
        await vm.factoryResetKeyboard()
        XCTAssertEqual(vm.toastMessage, "键盘已恢复出厂设置，键位已核对")
        XCTAssertNil(vm.notice)
        XCTAssertEqual(vm.keymapBackups.map { S99Protocol.decodeKeymap(bytes: $0.normal)[caps] }, [.key(hidUsage: 57), escape], "the state before can be brought back")
    }

    func testResetWithoutAnAnswerIsNotASuccess() async {
        let keyboard = SimulatedKeyboard(.wired), vm = await connected(keyboard)
        vm.persisted.lightBarBeforeSignal = S99LightBarState()
        keyboard.fault = { keyboard, _ in keyboard.writes.isEmpty ? nil : .silence(isStored: false) }
        await vm.factoryResetKeyboard()
        XCTAssertEqual(vm.notice?.title, "暂时无法确认结果")
        XCTAssertNotEqual(vm.toastMessage, "键盘已恢复出厂设置，键位已核对")
        XCTAssertFalse(vm.canWriteSettings)
        XCTAssertFalse(vm.deviceState.isSyncedWithHardware)
        XCTAssertNil(vm.persisted.lightBarBeforeSignal)
        XCTAssertEqual(keyboard.writes.count, 1, "asked for once")
    }

    func testAKeyboardThatDoesNotResetIsFoundOut() async {
        let keyboard = SimulatedKeyboard(.wired)
        keyboard.setKey(caps, escape)
        keyboard.resetErases = false
        let vm = await connected(keyboard)
        await vm.factoryResetKeyboard()
        XCTAssertEqual(vm.notice?.title, "键位和出厂时不完全一样")
        XCTAssertTrue(vm.notice?.text.contains("Caps Lock") ?? false, vm.notice?.text ?? "")
    }

    // MARK: - The rest

    func testAKeyboardConnectedDuringSomethingElseIsReadAfterwards() async {
        let a = SimulatedKeyboard(.wired), b = SimulatedKeyboard(.wired), vm = await connected(a, pace: 0.2)
        let reading = Task { await vm.syncFromHardware() }
        await until("busy") { vm.isBusy }
        b.setKey(34, mute)
        await plug(b, into: vm)?.value
        _ = await reading.value
        await until("read") { vm.deviceState.isSyncedWithHardware }
        XCTAssertEqual(vm.hardwareValue(layer: .normal, index: 34), mute)
    }

    func testAMacThatCannotSaveSaysSo() async throws {
        let vm = model()
        try FileManager.default.removeItem(at: folder)
        vm.savePersisted()
        XCTAssertTrue(vm.toastMessage?.contains("没能保存") ?? false)
    }

    func testEmptyingAMacroCanBeTakenBack() async {
        let vm = model(), session = MacroSession(), id = vm.persisted.macros[0].id
        session.change(id, in: vm) { $0.events = [] }
        XCTAssertTrue(session.canUndo(id))
        session.undo(in: vm)
        XCTAssertEqual(vm.persisted.macros[0].events.count, 2)
    }
}
