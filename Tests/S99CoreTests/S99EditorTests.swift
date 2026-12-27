import XCTest
@testable import S99Core

/// The parts of the editors that can be checked without a window.
final class S99EditorTests: XCTestCase {
    // MARK: - Effects

    func testTheGalleryHoldsEveryEffectOnce() {
        XCTAssertEqual(Set(S99LightingMode.gallery), Set(S99LightingMode.allCases).subtracting([.off]))
        XCTAssertEqual(S99LightingMode.gallery.count, 19)
        XCTAssertEqual(S99LightingMode.gallery.prefix(5), [.wave, .breathing, .snowTrace, .endlessFlow, .customPerKey])
        // The colourful ones come last, or the page looks motley.
        XCTAssertEqual(S99LightingMode.gallery.suffix(4), [.meteor, .blooming, .united, .fastFurious])
        for mode in S99LightingMode.gallery where mode.needsTyping { XCTAssertEqual(mode.kind, .typing) }
        for kind in S99LightingMode.Kind.allCases { XCTAssertTrue(S99LightingMode.gallery.contains { $0.kind == kind }) }
    }

    func testMoonlightWandersOverTheWholeBoard() {
        let places = (0..<170).map { S99MoonPath.crest(at: Double($0) / 10) }.filter { $0.strength > 0.99 }.map(\.u)
        XCTAssertLessThan(places.min()!, 0.12)
        XCTAssertGreaterThan(places.max()!, 0.88)
        for step in 0..<200 { XCTAssertTrue((0.4...0.75).contains(S99MoonPath.v(at: Double(step % 20) / 19, Double(step)))) }
    }

    // MARK: - Search

    private func found(_ text: String, macros: [String] = []) -> [String] {
        S99KeyCatalog.search(text, macros: macros).flatMap { section in section.items.map { "\(section.title):\($0.label)" } }
    }

    func testSearchLooksThroughEveryCategory() {
        XCTAssertEqual(found("复制"), ["快捷键:复制"])
        XCTAssertEqual(found("COPY"), ["快捷键:复制"])
        XCTAssertEqual(found("音量"), ["多媒体:音量 +", "多媒体:音量 -"])
        XCTAssertEqual(found("左键"), ["鼠标系统:鼠标左键"])
        XCTAssertEqual(found("快速", macros: ["打招呼", "快速复制粘贴"]), ["宏:快速复制粘贴"])
        XCTAssertEqual(S99KeyCatalog.search("快速", macros: ["打招呼", "快速复制粘贴"])[0].items[0].tuple, .macro(index: 1, mode: .repeatCount))
        XCTAssertEqual(found("f1").first, "按键:F1")
        XCTAssertEqual(found("c").filter { !$0.hasPrefix("按键") }, ["快捷键:复制", "快捷键:剪切", "多媒体:计算器", "鼠标系统:鼠标左键", "鼠标系统:鼠标右键", "鼠标系统:鼠标中键"])
        XCTAssertTrue(found("   ").isEmpty)
        XCTAssertTrue(found("没有这个").isEmpty)
    }

    func testCombinationsAreFoundHoweverTheyAreSpelled() {
        for text in ["⌘C", "cmd c", "Command+C", "⌘ c"] { XCTAssertEqual(found(text), ["快捷键:复制"], text) }
        XCTAssertEqual(found("shift cmd k"), ["组合键:⇧⌘K"])
        XCTAssertEqual(S99KeyCatalog.combo(from: "ctrl+alt+delete"), .normalKey(hidUsage: 76, modifiers: 0x05))
        XCTAssertEqual(S99KeyCatalog.combo(from: "⌘Num 1"), .normalKey(hidUsage: 89, modifiers: 0x08))
        XCTAssertNil(S99KeyCatalog.combo(from: "c"))
        XCTAssertNil(S99KeyCatalog.combo(from: "cmd"))
        XCTAssertNil(S99KeyCatalog.combo(from: "cmd c v"))
    }

    // MARK: - Macros in real time

    /// ⌘C as in the default macro: both keys overlap.
    private let copy = [(true, 227, 15), (true, 6, 20), (false, 6, 15), (false, 227, 40)].map {
        S99MacroEvent(isKeyDown: $0.0, hidKeyCode: UInt8($0.1), keyLabel: "", delayMs: UInt16($0.2))
    }

    private func line(_ events: [S99MacroEvent]) -> String {
        zip(events, S99MacroClock(events).times).map { "\($0.isKeyDown ? "+" : "-")\(S99KeyCatalog.hidUsageName($0.hidKeyCode))@\($1)" }.joined(separator: " ")
    }

    func testTheClockAddsUpThePauses() {
        let clock = S99MacroClock(copy)
        XCTAssertEqual(clock.times, [0, 15, 35, 50])
        XCTAssertEqual(clock.total, 90)
        XCTAssertEqual([0, 14.9, 15, 49, 500].map { clock.position(at: $0) }, [0, 0, 1, 2, 3])
        XCTAssertNil(clock.position(at: -1))
        XCTAssertEqual(S99MacroClock([]).total, 0)
    }

    func testMovingAnEndLeavesTheOthersInPlace() {
        let longer = S99MacroTimeline.moving(copy[2].id, to: 45, in: copy)
        XCTAssertEqual(line(longer.events), "+左 ⌘@0 +C@15 -C@45 -左 ⌘@50")
        XCTAssertEqual(longer.shift, 0)
        XCTAssertEqual(S99MacroClock(longer.events).total, 90)
    }

    func testAnEndMayPassOtherKeys() {
        let past = S99MacroTimeline.moving(copy[2].id, to: 80, in: copy).events
        XCTAssertEqual(line(past), "+左 ⌘@0 +C@15 -左 ⌘@50 -C@80")
        // The pause at the end belongs to the macro, not to the event that used to be last.
        XCTAssertEqual(S99MacroClock(past).total, 120)
        XCTAssertEqual(line(S99MacroTimeline.moving(copy[2].id, to: 35, in: past).events), line(copy))
    }

    func testAKeyIsHeldForAtLeastOneMillisecond() {
        XCTAssertEqual(line(S99MacroTimeline.moving(copy[2].id, to: -5, in: copy).events), "+左 ⌘@0 +C@15 -C@16 -左 ⌘@50")
        XCTAssertEqual(line(S99MacroTimeline.moving(copy[1].id, to: 500, in: copy).events), "+左 ⌘@0 +C@34 -C@35 -左 ⌘@50")
        XCTAssertEqual(line(S99MacroTimeline.moving(copy[1].id, to: -500, in: copy).events), "+左 ⌘@0 +C@0 -C@35 -左 ⌘@50")
    }

    func testTheSameKeyIsNotPressedTwiceAtOnce() {
        let twice = [(true, 6), (false, 6), (true, 6), (false, 6)].map { S99MacroEvent(isKeyDown: $0.0, hidKeyCode: $0.1, keyLabel: "", delayMs: 10) }
        XCTAssertEqual(line(S99MacroTimeline.moving(twice[1].id, to: 25, in: twice).events), "+C@0 -C@20 +C@20 -C@30")
        XCTAssertEqual(line(S99MacroTimeline.moving(twice[2].id, to: 2, in: twice).events), "+C@0 -C@10 +C@10 -C@30")
    }

    func testTheMacroStartsWithItsFirstEvent() {
        let later = S99MacroTimeline.moving(copy[0].id, to: 10, in: copy)
        XCTAssertEqual(later.shift, 10)
        XCTAssertEqual(line(later.events), "+左 ⌘@0 +C@5 -C@25 -左 ⌘@40")
        let last = S99MacroTimeline.moving(copy[0].id, to: 40, in: copy)
        XCTAssertEqual(last.shift, 15)
        XCTAssertEqual(line(last.events), "+C@0 -C@20 +左 ⌘@25 -左 ⌘@35")
        XCTAssertEqual(S99MacroTimeline.moving(UUID(), to: 40, in: copy).events, copy)
    }

    func testSettingsOfEarlierVersionsStillOpen() throws {
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(S99StudioPersistedData())) as? [String: Any])
        for key in ["boardShare", "macroShowsSteps"] { data[key] = nil }
        let old = try JSONDecoder().decode(S99StudioPersistedData.self, from: JSONSerialization.data(withJSONObject: data))
        XCTAssertNil(old.boardShare)
        XCTAssertEqual(old.macros.count, 1)
    }
}
