import XCTest
@testable import S99Core

final class S99MacroReadingTests: XCTestCase {
    private func read(_ steps: [(UInt8, Bool)]) -> String {
        S99MacroReading.text(steps.map { S99MacroEvent(isKeyDown: $0.1, hidKeyCode: $0.0, keyLabel: "") })
    }

    private func tap(_ keys: UInt8...) -> [(UInt8, Bool)] { keys.flatMap { [($0, true), ($0, false)] } }

    func testCopyAndPaste() {
        XCTAssertEqual(read([(227, true), (6, true), (6, false), (227, false), (227, true), (25, true), (25, false), (227, false)]), "⌘C → ⌘V")
        // Command held throughout, or let go of first: the same to whoever types it.
        XCTAssertEqual(read([(227, true)] + tap(6, 25) + [(227, false)]), "⌘C → ⌘V")
        XCTAssertEqual(read([(227, true), (6, true), (227, false), (6, false)]), "⌘C")
        XCTAssertEqual(read([(225, true), (227, true)] + tap(33) + [(227, false), (225, false)]), "⇧⌘4")
    }

    func testTyping() {
        XCTAssertEqual(read(tap(11, 8, 15, 15, 18, 44, 26, 18, 21, 15, 7)), "hello world")
        XCTAssertEqual(read([(225, true)] + tap(11) + [(225, false)] + tap(12, 40)), "Hi → Enter")
        XCTAssertEqual(read(tap(4, 44)), "a␣")
        XCTAssertEqual(read(tap(44)), "␣")
        XCTAssertEqual(read([(225, true)] + tap(30) + [(225, false)]), "⇧1")
    }

    func testTheRest() {
        XCTAssertEqual(read([]), "")
        XCTAssertEqual(read(tap(227)), "⌘")
        XCTAssertEqual(read([(227, true)]), "⌘")
        XCTAssertEqual(read(tap(43, 43, 43, 40)), "Tab × 3 → Enter")
        XCTAssertEqual(read(tap(79, 81)), "右箭头 → 下箭头")
        XCTAssertEqual(read([(6, false)]), "", "a release alone types nothing")
        XCTAssertEqual(S99MacroReading.text([S99MacroEvent(isMouse: true, isKeyDown: true, hidKeyCode: 1, keyLabel: "")]), "鼠标键")
    }
}
