import XCTest
@testable import S99Core

final class S99KeymapTests: XCTestCase {
    private let copy = S99KeyTuple.normalKey(hidUsage: 6, modifiers: 0x08)
    private let mute = S99KeyTuple.consumerMedia(usage16: 0x00E2)

    // MARK: - Artwork

    func testEveryKeyHasAKeycapInTheArtwork() {
        XCTAssertEqual(Set(S99ArtworkGeometry.keycaps.map(\.index)), Set(S99LayoutData.keys.map(\.index)))
        let bounds = CGRect(origin: .zero, size: S99ArtworkGeometry.size)
        for cap in S99ArtworkGeometry.keycaps {
            XCTAssertTrue(bounds.contains(cap.hitRect), "key \(cap.index)")
            XCTAssertTrue(cap.base.contains(cap.face), "key \(cap.index)")
        }
    }

    func testClickTargetsDoNotOverlap() {
        let caps = S99ArtworkGeometry.keycaps
        for (i, a) in caps.enumerated() {
            for b in caps[(i + 1)...] {
                let shared = a.hitRect.intersection(b.hitRect)
                XCTAssertTrue(shared.isNull || shared.width < 1.5 || shared.height < 1.5, "\(a.index) / \(b.index): \(shared)")
            }
        }
    }

    func testArtworkOrderMatchesTheLogicalLayout() {
        // Keys sharing a logical row must also read left to right in the artwork.
        for (_, row) in Dictionary(grouping: S99LayoutData.keys, by: \.top) {
            let logical = row.sorted { $0.left < $1.left }.map(\.index)
            let drawn = row.sorted { S99ArtworkGeometry.keycap($0.index)!.base.midX < S99ArtworkGeometry.keycap($1.index)!.base.midX }.map(\.index)
            XCTAssertEqual(logical.filter { $0 != 79 && $0 != 95 }, drawn.filter { $0 != 79 && $0 != 95 })
        }
    }

    // MARK: - Finding a pressed key

    func testKeyCodesResolveToPhysicalKeys() {
        XCTAssertEqual(S99LayoutData.keyIndex(forCGKeyCode: 0, macMode: true), 49)    // A
        XCTAssertEqual(S99LayoutData.keyIndex(forCGKeyCode: 53, macMode: true), 0)    // Esc
        XCTAssertEqual(S99LayoutData.keyIndex(forCGKeyCode: 76, macMode: true), 111)  // Num Enter
        XCTAssertEqual(S99LayoutData.keyIndex(forCGKeyCode: 60, macMode: true), 77)   // right Shift
        XCTAssertNil(S99LayoutData.keyIndex(forCGKeyCode: 200, macMode: true))
    }

    func testMacModeSwapsOptionAndCommandPositions() {
        XCTAssertEqual(S99LayoutData.keyIndex(forCGKeyCode: 55, macMode: true), 82)   // Command is the Alt key
        XCTAssertEqual(S99LayoutData.keyIndex(forCGKeyCode: 58, macMode: true), 81)   // Option is the Win key
        XCTAssertEqual(S99LayoutData.keyIndex(forCGKeyCode: 55, macMode: false), 81)
        XCTAssertEqual(S99LayoutData.keyIndex(forCGKeyCode: 58, macMode: false), 82)
    }

    // MARK: - Assignable keys

    func testModifiersUseTheSameEncodingAsTheFactoryMap() {
        for name in ["Left Ctrl", "Left Shift", "Left Alt", "Left Win", "Right Ctrl", "Right Shift", "Right Alt"] {
            let factory = S99LayoutData.keys.first { $0.name == name }!.defaultValue
            XCTAssertTrue(S99KeyCatalog.basicItems.contains { $0.tuple == factory }, name)
        }
        XCTAssertEqual(S99KeyTuple.key(hidUsage: 231), S99KeyTuple(32, 128, 0))
        XCTAssertEqual(S99KeyTuple.key(hidUsage: 4), S99KeyTuple(32, 0, 4))
        XCTAssertEqual(S99KeyTuple.key(hidUsage: 227).shortDescription, "左 ⌘")
        XCTAssertEqual(S99KeyTuple.normalKey(hidUsage: 33, modifiers: 0x0A).shortDescription, "⇧⌘4")
    }

    func testEveryFactoryKeyCanBeAssignedAgain() {
        let assignable = Set(S99KeyCatalog.basicItems.map(\.tuple))
        for key in S99LayoutData.keys where key.defaultValue != .fnKey {
            XCTAssertTrue(assignable.contains(key.defaultValue), key.name)
        }
    }

    // MARK: - Draft

    func testWritingADraftKeepsEveryOtherKeyAsReadFromTheKeyboard() {
        var onKeyboard = S99LayoutData.defaultNormalBytes
        onKeyboard = S99Protocol.applyKeyUpdate(baseBytes: onKeyboard, keyIndex: 48, value: .normalKey(hidUsage: 41))
        var draft = S99KeymapDraft()
        draft.stage([1: copy], on: .normal, hardware: S99Protocol.decodeKeymap(bytes: onKeyboard))

        let fn = [UInt8](repeating: 0, count: 384)
        let after = try! S99KeyWrite(keys: [.normal: draft.edits(on: .normal)]).applied(to: [.normal: onKeyboard, .fn: fn])
        let sent = S99Protocol.decodeKeymap(bytes: after[.normal]!)
        XCTAssertEqual(sent[1], copy)
        XCTAssertEqual(sent[48], .normalKey(hidUsage: 41), "an existing remap must survive")
        XCTAssertEqual(sent.filter { $0.value != S99Protocol.decodeKeymap(bytes: onKeyboard)[$0.key] }.count, 1)
        XCTAssertEqual(after[.fn], fn)
    }

    func testStagingTheCurrentValueClearsTheEdit() {
        var draft = S99KeymapDraft()
        draft.stage([1: copy], on: .normal, hardware: S99LayoutData.defaultNormalMap)
        XCTAssertEqual(draft.count, 1)
        draft.stage([1: S99LayoutData.defaultNormalMap[1]!], on: .normal, hardware: S99LayoutData.defaultNormalMap)
        XCTAssertTrue(draft.isEmpty)
    }

    func testUndoRevertsOneStepAtATime() {
        var draft = S99KeymapDraft()
        draft.stage([1: copy], on: .normal, hardware: [:])
        draft.stage([1: mute, 2: mute], on: .normal, hardware: [:])
        draft.stage([5: copy], on: .fn, hardware: [:])

        XCTAssertEqual(draft.undo().map(\.index), [5])
        XCTAssertNil(draft[.fn, 5])
        draft.undo()
        XCTAssertEqual(draft[.normal, 1], copy)
        XCTAssertNil(draft[.normal, 2])
        draft.undo()
        XCTAssertTrue(draft.isEmpty)
        XCTAssertFalse(draft.canUndo)
        XCTAssertTrue(draft.undo().isEmpty)
    }

    // MARK: - Storage

    func testSettingsFromBeforeDraftsStillLoad() throws {
        let store = ProfileStore(directory: try temporaryDirectory())
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(S99StudioPersistedData())) as! [String: Any]
        old["keymapDraft"] = nil
        old["pollBatteryIntervalSeconds"] = 77
        try JSONSerialization.data(withJSONObject: old).write(to: store.fileURL)
        XCTAssertEqual(store.load().pollBatteryIntervalSeconds, 77)
    }

    func testUnreadableSettingsAreKeptAside() throws {
        let dir = try temporaryDirectory()
        let store = ProfileStore(directory: dir)
        try Data("{ broken".utf8).write(to: store.fileURL)
        try store.save(store.load())
        let kept = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("unreadable") }
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent(kept[0]), encoding: .utf8), "{ broken")
    }

    func testKeymapBackupsSkipDuplicates() throws {
        let store = ProfileStore(directory: try temporaryDirectory())
        let factory = S99LayoutData.defaultNormalBytes, fn = [UInt8](repeating: 0, count: 384)
        let edited = S99Protocol.applyKeyUpdate(baseBytes: factory, keyIndex: 1, value: copy)
        for (normal, seconds) in [(factory, 1_000_000.0), (factory, 2_000_000), (edited, 3_000_000)] {
            try store.backUpKeymap(S99KeymapBackup(date: Date(timeIntervalSince1970: seconds), normal: normal, fn: fn, product: "VGN S99", connection: .dongle24G, firmware: "v1.14"))
        }
        XCTAssertEqual(store.keymapBackups().count, 2)
        XCTAssertEqual(store.keymapBackups().first?.normal, edited)
        XCTAssertEqual(store.keymapBackups().first?.bytesRead, 360)
    }

    func testTwoBackupsWithinOneSecondAreBothKept() throws {
        let store = ProfileStore(directory: try temporaryDirectory()), fn = [UInt8](repeating: 0, count: 384)
        for (index, time) in [1_000_000.0, 1_000_000.2].enumerated() {
            try store.backUpKeymap(S99KeymapBackup(
                date: Date(timeIntervalSince1970: time), normal: S99Protocol.applyKeyUpdate(baseBytes: S99LayoutData.defaultNormalBytes, keyIndex: index, value: copy), fn: fn
            ))
        }
        XCTAssertEqual(store.keymapBackups().count, 2)
    }

    func testABackupThatCannotBeKeptIsNoticed() throws {
        let directory = try temporaryDirectory(), store = ProfileStore(directory: directory)
        try Data().write(to: directory.appendingPathComponent("KeymapBackups")) // a file where the folder should be
        XCTAssertThrowsError(try store.backUpKeymap(S99KeymapBackup(normal: S99LayoutData.defaultNormalBytes, fn: [UInt8](repeating: 0, count: 384))))
    }

    func testBackupsFromEarlierVersionsStillLoad() throws {
        let directory = try temporaryDirectory(), folder = directory.appendingPathComponent("KeymapBackups")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["date": 1000, "normal": S99LayoutData.defaultNormalBytes, "fn": [Int](repeating: 0, count: 384)])
            .write(to: folder.appendingPathComponent("keymap-20261225-220512.json"))
        XCTAssertEqual(ProfileStore(directory: directory).keymapBackups().first?.normal, S99LayoutData.defaultNormalBytes)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}

final class S99LightingPreviewTests: XCTestCase {
    func testWhiteIsShownAsThePalePinkOfTheRealKeyLights() {
        XCTAssertEqual(S99RGBColor.white.onKeyboard.hexString, "#FFB7C6")
        XCTAssertEqual(S99RGBColor.white.onPlate.hexString, "#FF7A99")
        for pure in ["#FF0000", "#00FF00", "#0000FF", "#7F7F00", "#7F007F", "#007F7F", "#000000"] {
            XCTAssertEqual(S99RGBColor(hex: pure).onKeyboard.hexString, pure)
            XCTAssertEqual(S99RGBColor(hex: pure).onPlate.hexString, pure)
        }
    }

    /// Seen on the keyboard: direction byte 1, the default, runs right to left and 0 left to right.
    func testFlowingEffectsRunTheSameWayAsTheKeyboard() {
        func brightest(_ mode: S99LightingMode, forward: Bool, _ time: Double) -> Double {
            var state = S99LightingState()
            state.mode = mode
            state.speed = 2
            state.directionForward = forward
            state.rainbowChroma = false
            state.color = S99RGBColor(r: 255, g: 255, b: 255)
            return stride(from: 0.2, through: 0.8, by: 0.005).max { a, b in
                func level(_ u: Double) -> Int { Int(S99LightingPreview.color(for: state, key: 1, u: u, v: 0.5, time: time)?.r ?? 0) }
                return level(a) < level(b)
            }!
        }
        for mode in [S99LightingMode.wave, .flyingClouds] {
            // Pick a moment at which the bright spot is well inside the board, then look a little later.
            let time = stride(from: 0.0, to: 8, by: 0.05).first { (0.45...0.55).contains(brightest(mode, forward: true, $0)) }!
            XCTAssertLessThan(brightest(mode, forward: true, time + 0.12), brightest(mode, forward: true, time), "\(mode)")
            let other = stride(from: 0.0, to: 8, by: 0.05).first { (0.45...0.55).contains(brightest(mode, forward: false, $0)) }!
            XCTAssertGreaterThan(brightest(mode, forward: false, other + 0.12), brightest(mode, forward: false, other), "\(mode)")
        }
    }

    /// The preview is only useful if each effect can be told from the others.
    func testNoTwoEffectsLookTheSame() {
        for rainbow in [true, false] {
            var frames: [S99LightingMode: [S99RGBColor?]] = [:]
            for mode in S99LightingMode.allCases where mode != .off && mode != .customPerKey {
                var state = S99LightingState()
                state.enabled = true
                state.mode = mode
                state.brightness = 4
                state.rainbowChroma = rainbow
                state.color = S99RGBColor(r: 0, g: 128, b: 255)
                frames[mode] = [0.4, 1.4, 2.9, 5.3].flatMap { time in
                    S99ArtworkGeometry.keycaps.map { cap in
                        S99LightingPreview.color(
                            for: state, key: cap.index,
                            u: cap.base.midX / S99ArtworkGeometry.size.width, v: cap.base.midY / S99ArtworkGeometry.size.height, time: time
                        )
                    }
                }
                XCTAssertTrue(frames[mode]!.contains { $0 != nil }, "\(mode) stays dark")
            }
            let modes = Array(frames.keys)
            for (i, a) in modes.enumerated() {
                for b in modes[(i + 1)...] {
                    let same = zip(frames[a]!, frames[b]!).filter { $0 == $1 && $0 != nil }.count
                    XCTAssertLessThan(same, 60, "\(a) and \(b), rainbow \(rainbow)")
                }
            }
        }
    }
}

final class S99EffectTimingTests: XCTestCase {
    /// Timed on the keyboard at speed 2.
    func testRoundsLastAsLongAsOnTheKeyboard() {
        var lighting = S99LightingState()
        lighting.mode = .lightTrial
        XCTAssertEqual(S99LightingPreview.period(of: lighting)!, 15, accuracy: 0.001)
        var bar = S99LightBarState()
        bar.select(.neon, brightness: 4)
        XCTAssertEqual(bar.period!, 12, accuracy: 0.001)
        bar.select(.breathing, brightness: 4)
        XCTAssertEqual(bar.period!, 4, accuracy: 0.001)
        XCTAssertNil(bar.previewColor(at: 0.5, time: 2), "dark halfway through a breath")
    }

    func testTheFlowClimbsAndNeverGoesDark() {
        var bar = S99LightBarState()
        bar.select(.flow, brightness: 4)
        bar.rainbow = false
        bar.rawColor = 3
        func level(_ y: Double, _ t: Double) -> Int { Int(bar.previewColor(at: y, time: t)?.g ?? 0) }
        func peak(_ t: Double) -> Double { stride(from: 0.0, through: 1, by: 0.01).max { level($0, t) < level($1, t) }! }
        let t = stride(from: 0.0, to: 4, by: 0.05).first { (0.5...0.7).contains(peak($0)) }!
        XCTAssertLessThan(peak(t + 0.3), peak(t), "from the bottom to the top")
        XCTAssertGreaterThan(stride(from: 0.0, through: 1, by: 0.05).map { level($0, t) }.min()!, 40)
    }
}

final class S99MacroTimelineTests: XCTestCase {
    private func events(_ steps: [(UInt8, Bool)]) -> [S99MacroEvent] {
        steps.map { S99MacroEvent(isKeyDown: $0.1, hidKeyCode: $0.0, keyLabel: "") }
    }

    func testKeysHeldTogetherLieInSeparateLanes() {
        // Command down, C tapped, Command up, then V alone.
        let steps = events([(227, true), (6, true), (6, false), (227, false), (25, true), (25, false)])
        let timeline = S99MacroTimeline(steps)
        XCTAssertEqual(timeline.laneCount, 2)
        XCTAssertEqual(timeline.presses.map(\.hidKeyCode), [227, 6, 25])
        XCTAssertEqual(timeline.presses.map(\.start), [0, 1, 4])
        XCTAssertEqual(timeline.presses.map(\.end), [3, 2, 5])
        XCTAssertEqual(timeline.presses.map(\.lane), [0, 1, 0])
        XCTAssertEqual(timeline.presses[0].eventIDs, [steps[0].id, steps[3].id])
        XCTAssertTrue(timeline.presses[0].isDown(after: 2))
        XCTAssertFalse(timeline.presses[0].isDown(after: 3))
    }

    func testUnfinishedAndOverlappingPresses() {
        // B goes down before A comes up; C is never released; a stray release stands alone.
        let timeline = S99MacroTimeline(events([(4, true), (5, true), (4, false), (5, false), (9, false), (6, true)]))
        XCTAssertEqual(timeline.presses.map(\.lane), [0, 1, 0, 0])
        XCTAssertEqual(timeline.presses.map(\.end), [2, 3, 4, nil])
        XCTAssertEqual(timeline.presses[2].start, 4)
        XCTAssertEqual(S99MacroTimeline([]).laneCount, 0)
    }

    func testPictureAndUsagesAgreeInBothLayouts() {
        for macMode in [true, false] {
            for key in S99LayoutData.keys where key.index != 90 {
                let usage = S99LayoutData.hidUsage(ofKey: key.index, macMode: macMode)
                XCTAssertNotNil(usage, key.name)
                XCTAssertEqual(usage.flatMap { S99LayoutData.keyIndex(forHID: $0, macMode: macMode) }, key.index, key.name)
            }
        }
        XCTAssertNil(S99LayoutData.hidUsage(ofKey: 90, macMode: true), "Fn never leaves the keyboard")
        XCTAssertEqual(S99LayoutData.hidUsage(ofKey: 82, macMode: true), 227)
        XCTAssertEqual(S99LayoutData.hidUsage(ofKey: 82, macMode: false), 226)
    }
}

final class S99MacroTriggerTests: XCTestCase {
    func testTriggersReadBackAsTheyWereMade() {
        for (mode, count) in [(S99MacroTriggerMode.repeatCount, 7), (.holdLoop, 1), (.toggleLoop, 1)] {
            let trigger = S99KeyTuple.macro(index: 3, mode: mode, repeatCount: UInt8(count)).macroTrigger
            XCTAssertEqual(trigger?.index, 3)
            XCTAssertEqual(trigger?.mode, mode)
            XCTAssertEqual(trigger?.repeatCount, count)
        }
        XCTAssertNil(S99KeyTuple.normalKey(hidUsage: 4).macroTrigger)
        XCTAssertEqual(S99KeyTuple.macro(index: 3, mode: .holdLoop).movedMacro(to: 2), .macro(index: 2, mode: .holdLoop))
    }

    private let old = S99KeyTuple.normalKey(hidUsage: 4), a = S99KeyTuple.normalKey(hidUsage: 5), b = S99KeyTuple.normalKey(hidUsage: 6)

    func testWritingSomeKeysLeavesTheOthersPending() {
        var draft = S99KeymapDraft()
        let play = S99KeyTuple.macro(index: 0, mode: .repeatCount)
        draft.stage([20: a], on: .normal, hardware: [:])
        draft.stage([13: play, 21: b], on: .normal, hardware: [:])
        draft.stage([5: b], on: .fn, hardware: [:])
        draft.settle(.normal, written: [13: play], stored: [13: play], before: [13: old])
        XCTAssertNil(draft[.normal, 13])
        XCTAssertEqual([draft[.normal, 20], draft[.normal, 21], draft[.fn, 5]], [a, b, b])
        // What is left can still be taken back, step by step.
        draft.undo()
        XCTAssertNil(draft[.fn, 5])
        XCTAssertEqual(draft.undo().map(\.index), [21])
        draft.undo()
        XCTAssertTrue(draft.isEmpty)
    }

    func testAKeyChangedWhileItWasBeingWrittenKeepsTheNewerChange() {
        var draft = S99KeymapDraft()
        draft.stage([20: a], on: .normal, hardware: [20: old])
        draft.stage([20: b], on: .normal, hardware: [20: old]) // while a is on its way
        draft.settle(.normal, written: [20: a], stored: [20: a], before: [20: old])
        XCTAssertEqual(draft[.normal, 20], b)
        draft.undo()
        XCTAssertNil(draft[.normal, 20], "undone, the key is what the keyboard holds now")
        XCTAssertFalse(draft.canUndo)
    }

    func testAChangeTakenBackWhileItWasBeingWrittenIsWrittenBack() {
        var draft = S99KeymapDraft()
        draft.stage([20: a], on: .normal, hardware: [20: old])
        draft.stage([20: old], on: .normal, hardware: [20: old])
        XCTAssertTrue(draft.isEmpty)
        draft.settle(.normal, written: [20: a], stored: [20: a], before: [20: old])
        XCTAssertEqual(draft[.normal, 20], old)
        draft.undo()
        XCTAssertTrue(draft.isEmpty)
    }

    func testAKeyThatWasNotTakenStaysPending() {
        var draft = S99KeymapDraft()
        draft.stage([20: a], on: .normal, hardware: [20: old])
        draft.settle(.normal, written: [20: a], stored: [20: old], before: [20: old])
        XCTAssertEqual(draft[.normal, 20], a)
        XCTAssertTrue(draft.canUndo)
    }

    func testEditsTheKeyboardHoldsAlreadyAreDropped() {
        var draft = S99KeymapDraft()
        draft.stage([20: a, 21: b], on: .normal, hardware: [:])
        draft.prune(.normal, stored: [20: a, 21: old])
        XCTAssertNil(draft[.normal, 20])
        XCTAssertEqual(draft[.normal, 21], b)
        draft.withdraw(.normal, 21)
        XCTAssertTrue(draft.isEmpty)
        draft.undo()
        XCTAssertEqual(draft[.normal, 21], b)
    }
}
