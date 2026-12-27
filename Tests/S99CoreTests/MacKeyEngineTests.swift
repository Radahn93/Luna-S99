import XCTest
@testable import S99Core

final class MacKeyEngineTests: XCTestCase {
    private var posted: [(key: Int64, isDown: Bool, flags: CGEventFlags)] = []
    private var starts = 0
    private var isPermitted = true
    private var front = "com.example.editor"

    private func engine(_ config: MacEnhancementConfig) -> MacKeyEngine {
        let engine = MacKeyEngine(
            mayControl: { self.isPermitted }, spawn: { _ in self.starts += 1 },
            post: { self.posted.append(($0.getIntegerValueField(.keyboardEventKeycode), $0.type == .keyDown, $0.flags)) }, frontApp: { self.front }
        )
        engine.updateConfig(config)
        return engine
    }

    private func config(_ rules: [MacRemapRule] = [], _ change: (inout MacEnhancementConfig) -> Void = { _ in }) -> MacEnhancementConfig {
        var config = MacEnhancementConfig()
        config.engineEnabled = true
        config.customRules = rules
        change(&config)
        return config
    }

    private func rule(_ source: UInt16, _ target: UInt16, app: String = "") -> MacRemapRule {
        MacRemapRule(name: "", sourceCGKeyCode: source, targetCGKeyCode: target, bundleIDFilter: app)
    }

    /// - Returns: the key code that gets through; nil if the event was swallowed
    @discardableResult
    private func send(_ type: CGEventType, _ key: UInt16, flags: UInt64 = 0, to engine: MacKeyEngine) -> (key: Int64, flags: CGEventFlags)? {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: type != .keyUp)!
        event.type = type
        event.flags = CGEventFlags(rawValue: flags)
        return engine.handleEvent(type: type, event: event).map { ($0.takeUnretainedValue().getIntegerValueField(.keyboardEventKeycode), $0.takeUnretainedValue().flags) }
    }

    // Right Option is down: the general flag and the one for its side.
    private let rightOption = CGEventFlags.maskAlternate.rawValue | 0x40, leftOption = CGEventFlags.maskAlternate.rawValue | 0x20

    func testItStartsOnceHoweverOftenItIsAsked() {
        let engine = engine(config())
        engine.updateConfig(config())
        engine.updateConfig(config([rule(0, 1)]))
        XCTAssertEqual(starts, 1)
        engine.stop()
        engine.updateConfig(config())
        XCTAssertEqual(starts, 2)
    }

    func testAPermissionGivenLaterFindsTheRightSettings() {
        isPermitted = false
        let engine = engine(config([rule(0, 1)]))
        XCTAssertEqual(starts, 0)
        isPermitted = true
        engine.updateConfig(config([rule(0, 1)]))
        XCTAssertEqual(starts, 1)
        XCTAssertEqual(send(.keyDown, 0, to: engine)?.key, 1)
    }

    func testAKeyComesUpAsWhatItWentDownAs() {
        let engine = engine(config([rule(0, 1, app: "com.example.editor")]))
        XCTAssertEqual(send(.keyDown, 0, to: engine)?.key, 1)
        front = "com.example.browser"
        XCTAssertEqual(send(.keyUp, 0, to: engine)?.key, 1)
        XCTAssertEqual(send(.keyDown, 0, to: engine)?.key, 0)
        front = "com.example.editor"
        XCTAssertEqual(send(.keyUp, 0, to: engine)?.key, 0)
    }

    /// The very example the page gives.
    func testRightOptionAsDelete() {
        let engine = engine(config([rule(61, 117)]))
        XCTAssertNil(send(.flagsChanged, 61, flags: rightOption, to: engine))
        XCTAssertEqual(posted.map(\.key), [117])
        XCTAssertEqual(posted.map(\.isDown), [true])
        XCTAssertFalse(posted[0].flags.contains(.maskAlternate), "Delete, not Option-Delete")
        // Another key meanwhile is not typed with Option.
        XCTAssertEqual(send(.keyDown, 0, flags: rightOption, to: engine)?.flags.contains(.maskAlternate), false)
        // Unless the other Option is really held.
        XCTAssertEqual(send(.keyDown, 0, flags: rightOption | leftOption, to: engine)?.flags.contains(.maskAlternate), true)
        XCTAssertNil(send(.flagsChanged, 61, flags: 0, to: engine))
        XCTAssertEqual(posted.map(\.isDown), [true, false])
        // The left one is left alone.
        XCTAssertEqual(send(.flagsChanged, 58, flags: leftOption, to: engine)?.key, 58)
        XCTAssertEqual(posted.count, 2)
    }

    func testNothingStaysDownAfterStopping() {
        let engine = engine(config([rule(61, 117), rule(0, 1)]))
        send(.flagsChanged, 61, flags: rightOption, to: engine)
        send(.keyDown, 0, to: engine)
        engine.stop()
        XCTAssertEqual(Set(posted.filter { !$0.isDown }.map(\.key)), [117, 1])
    }

    func testMediaKeysAreLetGoEvenWithAModifierAddedMeanwhile() {
        let engine = engine(config { $0.fRowAsMediaKeys = true })
        XCTAssertNil(send(.keyDown, 111, to: engine))
        XCTAssertNil(send(.keyUp, 111, flags: CGEventFlags.maskCommand.rawValue, to: engine))
        XCTAssertEqual(posted.count, 2)
        XCTAssertEqual(send(.keyDown, 111, flags: CGEventFlags.maskCommand.rawValue, to: engine)?.key, 111)
    }

    func testTheEditorOnlyOffersWhatWorks() {
        XCTAssertTrue(MacRemapRule.canStart(from: 61))
        XCTAssertFalse(MacRemapRule.canStart(from: 57))
        XCTAssertTrue(MacRemapRule.canEnd(in: 117))
        for modifier in [54, 55, 56, 57, 58, 59, 60, 61, 62] as [UInt16] { XCTAssertFalse(MacRemapRule.canEnd(in: modifier)) }
    }
}
