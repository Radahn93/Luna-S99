import XCTest
import AppKit
import S99Core
@testable import S99StudioApp

@MainActor
final class MacroRecordingTests: XCTestCase {
    private let vm = AppViewModel(demo: true), session = MacroSession()
    private var id: UUID!
    private let command: UInt = 0x100008

    override func setUp() async throws {
        vm.persisted.macros = [S99MacroDefinition(name: "宏 1")]
        id = vm.persisted.macros[0].id
        session.record(into: vm)
    }

    private func press(_ type: NSEvent.EventType, _ code: UInt16, at milliseconds: Int, flags: UInt = 0) {
        let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: flags), timestamp: 100 + Double(milliseconds) / 1000, windowNumber: 0, context: nil,
            characters: type == .flagsChanged ? "" : "x", charactersIgnoringModifiers: type == .flagsChanged ? "" : "x", isARepeat: false, keyCode: code
        )!
        session.receive(event, into: id, of: vm)
    }

    /// +⌘0 for a press at 0 ms, -C221 for a release at 221.
    private var line: String {
        let events = vm.persisted.macros[0].events
        return zip(events, S99MacroClock(events).times).map { "\($0.isKeyDown ? "+" : "-")\(S99KeyCatalog.hidUsageName($0.hidKeyCode).suffix(1))\($1)" }.joined(separator: " ")
    }

    /// As somebody really typed it: the first time Command is let go of before the C.
    func testCopyAndPasteAsTyped() {
        press(.flagsChanged, 55, at: 0, flags: command)
        press(.keyDown, 8, at: 112, flags: command)
        press(.flagsChanged, 55, at: 210)
        press(.keyUp, 8, at: 221)
        press(.flagsChanged, 55, at: 808, flags: command)
        press(.keyDown, 9, at: 1031, flags: command)
        press(.keyUp, 9, at: 1112, flags: command)
        press(.flagsChanged, 55, at: 1130)
        session.stop()
        XCTAssertEqual(line, "+⌘0 +C112 -⌘210 -C221 +⌘808 +V1031 -V1112 -⌘1130")
        XCTAssertEqual(S99MacroReading.text(vm.persisted.macros[0].events), "⌘C → ⌘V")
        XCTAssertEqual(vm.macroProblems, [])
    }

    func testAReleaseThatNeverComesIsPutBeforeCommands() {
        press(.flagsChanged, 55, at: 0, flags: command)
        press(.keyDown, 9, at: 100, flags: command)
        press(.flagsChanged, 55, at: 200)
        press(.keyDown, 4, at: 300)
        press(.keyUp, 4, at: 360)
        session.stop()
        XCTAssertEqual(line, "+⌘0 +V100 -V190 -⌘200 +H300 -H360")
        XCTAssertEqual(vm.macroProblems, [])
    }

    func testTheKeyThatStartedTheRecordingLeavesNothingBehind() {
        press(.keyUp, 36, at: 0)
        press(.keyDown, 4, at: 500)
        press(.keyUp, 4, at: 560)
        session.stop()
        XCTAssertEqual(line, "+H0 -H60")
    }

    func testNothingStaysDownAtTheEnd() {
        press(.flagsChanged, 56, at: 0, flags: 0x20002)
        press(.keyDown, 4, at: 50, flags: 0x20002)
        session.stop()
        XCTAssertEqual(line, "+⇧0 +H50 -H65 -⇧80")
        XCTAssertTrue(session.held.isEmpty)
        session.undo(in: vm)
        XCTAssertTrue(vm.persisted.macros[0].events.isEmpty, "one recording, one step")
    }

    func testTheSameKeyAgainWithoutAReleaseInBetween() {
        press(.keyDown, 4, at: 0)
        press(.keyDown, 4, at: 200)
        press(.keyUp, 4, at: 260)
        session.stop()
        XCTAssertEqual(vm.persisted.macros[0].events.map(\.isKeyDown), [true, false, true, false])
        XCTAssertEqual(vm.macroProblems, [])
    }

    func testAFullMacroEndsWithEveryKeyLetGo() {
        press(.flagsChanged, 56, at: 0, flags: 0x20002)
        for i in 0..<40 {
            press(.keyDown, 4, at: 100 + i * 100, flags: 0x20002)
            press(.keyUp, 4, at: 150 + i * 100, flags: 0x20002)
        }
        XCTAssertFalse(session.isRecording)
        XCTAssertEqual(vm.persisted.macros[0].events.count, 62)
        XCTAssertEqual(vm.macroProblems, [])
    }

    func testAFixedPause() {
        session.stop()
        session.usesFixedDelay = true
        session.fixedDelay = 30
        session.record(into: vm)
        press(.flagsChanged, 55, at: 0, flags: command)
        press(.keyDown, 8, at: 112, flags: command)
        press(.keyUp, 8, at: 180, flags: command)
        press(.flagsChanged, 55, at: 400)
        session.stop()
        XCTAssertEqual(line, "+⌘0 +C30 -C60 -⌘90")
    }
}
