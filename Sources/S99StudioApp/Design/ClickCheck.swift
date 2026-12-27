#if DEBUG
import SwiftUI
import AppKit
import S99Core

/// Development aid: `S99Studio --check-clicks` clicks every keycap in the picture with real mouse
/// events, at the centre and near the corners, and reports any click that chose another key.
@MainActor
enum ClickCheck {
    /// Where the keyboard was last laid out, from the top left of its window.
    static var boardFrame: CGRect?
    /// Where the parts that call themselves `isCheckedAs` lie in the window, counted from its top left.
    static var frames: [String: CGRect] = [:]
    private static var reporters: [String: UUID] = [:]

    struct Reported: ViewModifier {
        private final class Entry { var frame: CGRect? }
        let name: String
        @State private var id = UUID()
        @State private var last = Entry()

        func body(content: Content) -> some View {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { report($0) }
                // A list may bring a card back to the very place where it was: nothing has changed then.
                .onAppear { if let frame = last.frame { report(frame) } }
                .onDisappear {
                    // Or it makes the card anew, and the old one may go only after that.
                    if ClickCheck.reporters[name] == id { ClickCheck.frames[name] = nil }
                }
        }

        private func report(_ frame: CGRect) {
            last.frame = frame
            ClickCheck.frames[name] = frame
            ClickCheck.reporters[name] = id
        }
    }
    /// The bars of the macro on screen, the same way.
    static var barFrames: [UUID: CGRect] = [:]

    private final class Model: ObservableObject { @Published var selection: Int? }

    private struct Host: View {
        @ObservedObject var model: Model
        var body: some View { KeyboardStage(mode: .keymap(.normal), selection: $model.selection) }
    }

    static func run() -> Bool {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let clicks = click(onPictureOfWidth: 900), small = click(onPictureOfWidth: BoardSplit<EmptyView, EmptyView>.smallestBoard / KeyboardStage.proportion)
        var wrong = clicks.wrong + small.wrong.map { "smallest picture: \($0)" }
        wrong += runInsideTheFullWindow()
        wrong += runOnTheMacroPage()
        wrong += runOnThePicker()
        wrong += runUnderAStillPointer()
        wrong += runCapture()
        wrong += runOnTheTimeView()
        wrong += runColourTrial()
        wrong += runTheLightingPageInSmallWindows()
        print("\(clicks.count + small.count) clicks on \(S99ArtworkGeometry.keycaps.count) keys in two sizes, \(wrong.count) wrong")
        wrong.forEach { print("  \($0)") }
        return wrong.isEmpty
    }

    private static func click(onPictureOfWidth width: CGFloat) -> (count: Int, wrong: [String]) {
        let art = S99ArtworkGeometry.size
        let scale = width / art.width
        let size = NSSize(width: width, height: art.height * scale)
        let model = Model()
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Host(model: model))
        window.setContentSize(size)
        window.alphaValue = 0
        window.orderFrontRegardless()
        wait(0.6)

        var clicks = 0, wrong: [String] = []
        // Every key is clicked while a different one is selected, which is when an overlay could be in the way.
        for cap in S99ArtworkGeometry.keycaps where ProcessInfo.processInfo.environment["QUICK"] == nil {
            let r = cap.base.insetBy(dx: 5, dy: 5)
            let points = [CGPoint(x: r.midX, y: r.midY), CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)]
            for point in points {
                model.selection = cap.index == 52 ? 61 : 52
                wait(0.03)
                let location = NSPoint(x: point.x * scale, y: size.height - point.y * scale)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(
                        with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: clicks, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0
                    ) { window.sendEvent(event) }
                    wait(0.02)
                }
                clicks += 1
                if model.selection != cap.index {
                    let name = S99LayoutData.byIndex[cap.index]?.name ?? "\(cap.index)"
                    wrong.append("\(name) -> \(model.selection.flatMap { S99LayoutData.byIndex[$0]?.name } ?? "none")")
                }
            }
        }
        window.orderOut(nil)
        return (clicks, wrong)
    }

    // MARK: - Pages in a window

    /// Without a title bar: in a window that could come to the front but has not, the first click only does that.
    private static func open(_ view: MainWindowView) -> NSWindow {
        let size = NSSize(width: 1240, height: 820)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: view)
        window.setContentSize(size)
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        wait(1.2)
        return window
    }

    /// Presses the mouse at one place and lets go at another. Places count from the top left of the window.
    static func drag(in window: NSWindow, from: CGPoint, by distance: CGSize, clicks: Int = 1) {
        guard let height = window.contentView?.bounds.height else { return }
        func send(_ type: NSEvent.EventType, _ part: CGFloat) {
            let place = NSPoint(x: from.x + distance.width * part, y: height - from.y - distance.height * part)
            if let event = NSEvent.mouseEvent(
                with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 5000, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1
            ) { window.sendEvent(event) }
            wait(0.03)
        }
        send(.leftMouseDown, 0)
        if distance != .zero { for step in 1...8 { send(.leftMouseDragged, CGFloat(step) / 8) } }
        send(.leftMouseUp, 1)
        wait(0.1)
    }

    /// Clicks a key on the picture that was laid out last.
    static func click(on index: Int, in window: NSWindow) {
        guard let board = boardFrame, let cap = S99ArtworkGeometry.keycap(index) else { return }
        let scale = board.width / S99ArtworkGeometry.size.width
        drag(in: window, from: CGPoint(x: board.minX + cap.base.midX * scale, y: board.minY + cap.base.midY * scale), by: .zero)
    }

    static func key(_ type: NSEvent.EventType, _ code: UInt16, _ flags: UInt = 0, window: Int = 0, characters: String = "x") -> NSEvent? {
        NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: flags), timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window, context: nil, characters: type == .flagsChanged ? "" : characters, charactersIgnoringModifiers: type == .flagsChanged ? "" : characters, isARepeat: false, keyCode: code
        )
    }

    /// The bar between keyboard and panel: dragging it changes both, a double click puts it back. SwiftUI only takes
    /// this drag in the window in front, hence `FrontCheck`.
    static func runOnTheHandle(in window: NSWindow, vm: AppViewModel) -> [String] {
        guard let before = boardFrame else { return ["handle: keyboard not found"] }
        func handle() -> CGPoint { CGPoint(x: boardFrame!.midX, y: boardFrame!.maxY + 21) }
        var wrong: [String] = []
        drag(in: window, from: handle(), by: CGSize(width: 0, height: -70))
        wait(0.3)
        let smaller = boardFrame!
        if abs(before.height - 70 - smaller.height) > 3 { wrong.append("handle: \(before.height) became \(smaller.height) after 70 points up") }
        if vm.persisted.boardShare == nil { wrong.append("handle: the place was not remembered") }
        drag(in: window, from: handle(), by: CGSize(width: 0, height: -400))
        wait(0.3)
        let least = boardFrame!
        if abs(least.height - BoardSplit<EmptyView, EmptyView>.smallestBoard) > 1 { wrong.append("handle: smallest picture is \(least.height) high") }
        drag(in: window, from: handle(), by: CGSize(width: 0, height: 700))
        wait(0.3)
        let most = boardFrame!
        if most.height <= before.height || most.width > window.frame.width - 200 { wrong.append("handle: largest picture is \(most.size)") }
        // A double click is two clicks.
        for clicks in [1, 2] { drag(in: window, from: handle(), by: .zero, clicks: clicks) }
        wait(0.6)
        if vm.persisted.boardShare != nil || abs(boardFrame!.height - before.height) > 1 { wrong.append("handle: a double click left it at \(boardFrame!.height)") }
        print("  picture height by the handle: \([before, smaller, least, most, boardFrame!].map { Int($0.height.rounded()) })")
        return wrong
    }

    /// Pressing the keys a key shall send. While that lasts, they choose nothing on the picture.
    private static func runCapture() -> [String] {
        var wrong: [String] = []
        let command: UInt = 0x100008, shift: UInt = 0x20002
        func expect(_ what: String, _ events: [NSEvent?], _ value: S99KeyTuple?) {
            let selection = KeySelection(52)
            var got: S99KeyTuple?
            selection.capture { got = $0 }
            for event in events { if let event { selection.receive(event) } }
            print("  capturing \(what): \(got?.shortDescription ?? "nothing")")
            if got != value { wrong.append("capture, \(what): \(got?.shortDescription ?? "nothing")") }
            if selection.isCapturing != (value == nil && what != "Esc") { wrong.append("capture, \(what): did not end properly") }
            selection.stopCapture()
        }
        expect("Command C", [key(.flagsChanged, 55, command), key(.keyDown, 8, command)], .normalKey(hidUsage: 6, modifiers: 0x08))
        expect("Shift Command 4", [key(.flagsChanged, 55, command), key(.flagsChanged, 56, command | shift), key(.keyDown, 21, command | shift)], .normalKey(hidUsage: 33, modifiers: 0x0A))
        expect("F5", [key(.keyDown, 96)], .key(hidUsage: 62))
        expect("Shift alone", [key(.flagsChanged, 56, shift), key(.flagsChanged, 56)], .key(hidUsage: 225))
        expect("two modifiers let go again", [key(.flagsChanged, 55, command), key(.flagsChanged, 56, command | shift), key(.flagsChanged, 56, command), key(.flagsChanged, 55)], nil)
        expect("Esc", [key(.keyDown, 53)], nil)
        let selection = KeySelection(52)
        selection.capture { _ in }
        selection.key = 61
        if selection.isCapturing { wrong.append("capture: goes on after another key was chosen") }
        return wrong
    }

    /// Dragging the end of a bar, taking it back, and the play line.
    private static func runOnTheTimeView() -> [String] {
        let vm = AppViewModel(demo: true), session = MacroSession()
        barFrames = [:]
        let window = open(MainWindowView(vm: vm, page: .macros, macros: session))
        defer { window.orderOut(nil) }
        var wrong: [String] = []
        func line() -> String {
            let events = vm.persisted.macros[0].events
            return zip(events, S99MacroClock(events).times).map { "\($0.isKeyDown ? "+" : "-")\(S99KeyCatalog.hidUsageName($0.hidKeyCode).suffix(1))\($1)" }.joined(separator: " ")
        }
        func expect(_ what: String, _ wanted: String) {
            print("  time view, \(what): \(line())")
            if line() != wanted { wrong.append("time view, \(what): expected \(wanted)") }
        }
        let start = "+⌘0 +C15 -C35 -⌘50 +⌘90 +V105 -V125 -⌘140"
        expect("at first", start)
        let events = vm.persisted.macros[0].events
        guard let bar = barFrames[events[1].id] else { return ["time view: no bar for C"] }
        let perMillisecond = bar.width / 20
        // The release of C ten milliseconds later, then far beyond that of Command.
        drag(in: window, from: CGPoint(x: bar.maxX - 1, y: bar.midY), by: CGSize(width: 10 * perMillisecond, height: 0))
        wait(0.4)
        expect("C held 10 ms longer", "+⌘0 +C15 -C45 -⌘50 +⌘90 +V105 -V125 -⌘140")
        let now = barFrames[events[1].id] ?? bar, scale = now.width / 30
        drag(in: window, from: CGPoint(x: now.maxX - 1, y: now.midY), by: CGSize(width: 25 * scale, height: 0))
        wait(0.4)
        expect("C let go after Command", "+⌘0 +C15 -⌘50 -C70 +⌘90 +V105 -V125 -⌘140")
        session.undo(in: vm); session.undo(in: vm)
        wait(0.3)
        expect("two steps back", start)
        if session.canUndo(vm.persisted.macros[0].id) || !session.canRedo(vm.persisted.macros[0].id) { wrong.append("time view: a drag is more than one step") }
        session.redo(in: vm)
        wait(0.3)
        expect("one step forward", "+⌘0 +C15 -C45 -⌘50 +⌘90 +V105 -V125 -⌘140")
        session.undo(in: vm)

        session.scrub(to: 20, in: vm)
        if session.held != [82, 71] && session.held.count != 2 { wrong.append("time view: \(session.held) lit at 20 ms") }
        session.endScrub()
        session.scrub(to: 0, in: vm); session.endScrub()
        session.playInTime(vm)
        wait(0.15)
        if session.held.count != 1 || session.run == nil { wrong.append("time view: the preview lights \(session.held)") }
        wait(0.3) // 15 ms at an eighteenth of the speed have passed
        if session.held.count != 2 { wrong.append("time view: the preview lights \(session.held) instead of two keys") }
        wait(2.6)
        if session.run != nil || !session.held.isEmpty || session.cursor != 0 { wrong.append("time view: the preview does not end") }

        // Everything recorded in one go is taken back in one go.
        let id = vm.persisted.macros[0].id
        session.record(into: vm)
        for event in [key(.keyDown, 4), key(.keyUp, 4), key(.keyDown, 34), key(.keyUp, 34)] { if let event { session.receive(event, into: id, of: vm) } }
        session.stop()
        let count = vm.persisted.macros[0].events.count
        session.undo(in: vm)
        print("  recorded \(count - events.count) steps, after undo \(vm.persisted.macros[0].events.count) of \(events.count)")
        if count != events.count + 4 || vm.persisted.macros[0].events.count != events.count { wrong.append("time view: a recording is not one step") }
        print("  asks before writing: \(MacroWritePlan(vm: vm).summary.replacingOccurrences(of: "\n", with: " / "))")
        return wrong
    }

    /// A colour being tried stays on the picture while other settings are written.
    private static func runColourTrial() -> [String] {
        let vm = AppViewModel(demo: true), trial = ColourTrial()
        let before = vm.deviceState.lighting.color
        trial.colour = S99RGBColor(hex: "#123456")
        vm.deviceState.lighting.brightness = 2
        let sent = S99Protocol.encodeFunctionBuffer(
            base: vm.deviceState.rawFunctionBuffer, lighting: vm.deviceState.lighting, performance: vm.deviceState.performance, lightBar: vm.deviceState.lightBar
        )
        let decoded = S99Protocol.decodeFunctionBuffer(sent).0
        return decoded.color == before && decoded.brightness == 2 ? [] : ["trial colour: \(decoded.color.hexString) would be written with the brightness"]
    }

    /// Whichever effect is chosen, its whole card and the line saying when it takes effect are in sight, in the smallest window too and
    /// after the window has changed its size.
    private static func runTheLightingPageInSmallWindows() -> [String] {
        let vm = AppViewModel(demo: true)
        let window = open(MainWindowView(vm: vm, page: .lighting))
        defer { window.orderOut(nil) }
        var wrong: [String] = [], count = 0
        func look(_ title: String, _ place: String) {
            count += 1
            guard let list = frames["effects"], let status = frames["status"], let panel = frames["lighting panel"] else { wrong.append("lighting, \(place): nothing found"); return }
            if !panel.contains(status) { wrong.append("lighting, \(place), \(title): the status is out of sight") }
            guard let card = frames[title] else { wrong.append("lighting, \(place), \(title): no such card in the list"); return }
            if !list.insetBy(dx: 0, dy: -0.5).contains(card) { wrong.append("lighting, \(place), \(title): \(Int(card.minY))...\(Int(card.maxY)) is not within \(Int(list.minY))...\(Int(list.maxY))") }
        }
        func resize(_ width: CGFloat, _ height: CGFloat) { window.setContentSize(NSSize(width: width, height: height)); wait(0.35) }
        resize(980, 700)
        for mode in S99LightingMode.gallery + S99LightingMode.gallery.reversed() {
            vm.deviceState.lighting.mode = mode
            wait(0.45)
            look(mode.displayName, "980 x 700")
        }
        for mode in [S99LightingMode.customPerKey, .undercurrent, .fastFurious] {
            vm.deviceState.lighting.mode = mode
            for (width, height) in [(1500.0, 900.0), (980, 700), (1240, 820), (980, 700), (1700, 1000), (1100, 720)] as [(CGFloat, CGFloat)] {
                resize(width, height)
                look(mode.displayName, "\(Int(width)) x \(Int(height))")
            }
            for share in [0.55, 0.25] {
                vm.setBoardShare(share)
                wait(0.35)
                look(mode.displayName, "picture at \(share)")
            }
            vm.setBoardShare(nil)
        }
        print("  lighting page: chosen card and status looked for \(count) times, missing \(wrong.count)")
        return wrong
    }

    /// The whole keymap page, clicked the way a person does: one key after another without a pause for
    /// the effect to finish, with the pointer moving in between.
    private static func runInsideTheFullWindow() -> [String] {
        var selected: Int?
        let vm = AppViewModel(demo: true)
        var view = MainWindowView(vm: vm, page: .keymap)
        view.onSelect = { selected = $0 }
        let size = NSSize(width: 1240, height: 820)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size), styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: view)
        window.setContentSize(size)
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        wait(1.2)
        guard let board = boardFrame, let height = window.contentView?.bounds.height else { return ["full window: keyboard not found"] }

        func click(_ index: Int) {
            let cap = S99ArtworkGeometry.keycap(index)!
            let scale = board.width / S99ArtworkGeometry.size.width
            let point = NSPoint(x: board.minX + cap.base.midX * scale, y: height - (board.minY + cap.base.midY * scale))
            for type in [NSEvent.EventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1000 + index, clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .leftMouseDown ? 1 : 0
                ) { window.sendEvent(event) }
                wait(0.05)
            }
        }

        var wrong: [String] = []
        for (n, index) in [52, 61, 52, 5, 85, 48, 48, 13, 41, 111].enumerated() {
            let before = selected
            click(index)
            wait(0.12)
            let expected: Int? = before == index ? nil : index // the same key again puts it back
            let name = S99LayoutData.byIndex[index]?.name ?? "?"
            print("  window click \(n + 1) on \(name): \(selected.flatMap { S99LayoutData.byIndex[$0]?.name } ?? "none")")
            if selected != expected { wrong.append("full window, click \(n + 1) on \(name)") }
        }
        // Leaving the page forgets the key.
        if selected == nil { click(41) }
        wait(0.2)
        view.onSelect?(selected)
        vm.requestedPage = .lighting
        wait(0.5)
        vm.requestedPage = .keymap
        wait(0.5)
        print("  after leaving the page: \(selected.map(String.init) ?? "none")")
        if selected != nil { wrong.append("the key was remembered after leaving the page") }
        window.orderOut(nil)
        return wrong
    }

    /// Clicks and key presses on the macro page must end up in the macro.
    private static func runOnTheMacroPage() -> [String] {
        let vm = AppViewModel(demo: true), session = MacroSession()
        vm.deviceState.performance.osModeIsMac = true
        vm.persisted.macros = []
        let size = NSSize(width: 1240, height: 820)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size), styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: MainWindowView(vm: vm, page: .macros, macros: session))
        window.setContentSize(size)
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        wait(1.2)
        defer { window.orderOut(nil) }
        guard let board = boardFrame, let height = window.contentView?.bounds.height else { return ["macro page: keyboard not found"] }

        var wrong: [String] = []
        func expect(_ what: String, _ steps: String) {
            let events = session.macro(in: vm)?.events ?? []
            let found = events.map { "\($0.isKeyDown ? "+" : "-")\(S99KeyCatalog.hidUsageName($0.hidKeyCode))" }.joined(separator: " ")
            print("  \(what): \(found.isEmpty ? "empty" : found)")
            if found != steps { wrong.append("macro page, \(what): expected \(steps)") }
        }
        func click(_ index: Int) {
            let cap = S99ArtworkGeometry.keycap(index)!, scale = board.width / S99ArtworkGeometry.size.width
            let point = NSPoint(x: board.minX + cap.base.midX * scale, y: height - (board.minY + cap.base.midY * scale))
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 2000 + index, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0
                ) { window.sendEvent(event) }
                wait(0.05)
            }
            wait(0.1)
        }
        func press(_ type: NSEvent.EventType, _ code: UInt16, _ flags: UInt = 0) {
            if let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: flags), timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: type == .flagsChanged ? "" : "x", charactersIgnoringModifiers: type == .flagsChanged ? "" : "x", isARepeat: false, keyCode: code
            ) {
                // Handed over directly while recording: behind other windows, an input method such as Pinyin takes
                // the letters before the app sees them. (In front it does not; checked separately.)
                if session.isRecording, let id = session.macro(in: vm)?.id { session.receive(event, into: id, of: vm) } else { NSApp.sendEvent(event) }
            }
            wait(0.04)
        }

        click(52)
        expect("click on F without any macro", "+F -F")
        click(82)
        expect("click on Alt in the Mac layout", "+F -F +左 ⌘ -左 ⌘")
        click(90)
        expect("click on Fn", "+F -F +左 ⌘ -左 ⌘")

        session.addMacro(to: vm)
        wait(0.3)
        session.record(into: vm)
        press(.keyDown, 4); press(.keyUp, 4)                       // H
        let command: UInt = 0x100008
        press(.flagsChanged, 55, command)
        press(.keyDown, 8, command); press(.keyUp, 8, command)     // Command C
        press(.flagsChanged, 55)
        session.stop()
        press(.keyDown, 9); press(.keyUp, 9)                       // after the end
        expect("recording h, Command C", "+H -H +左 ⌘ +C -C -左 ⌘")
        session.play(vm)
        wait(0.1)
        if session.held.isEmpty || session.playing != 0 { wrong.append("macro page: the preview lights nothing") }
        wait(1.8)
        if !session.held.isEmpty || session.playing != nil { wrong.append("macro page: the preview does not end") }
        // Choosing the key that plays it, on the picture; then everything is written in one go.
        vm.stageKey(layer: .normal, index: 20, value: .normalKey(hidUsage: 5)) // has nothing to do with macros
        session.chooseTrigger(in: vm)
        wait(0.2)
        click(13)
        expect("choosing a trigger leaves the steps alone", "+H -H +左 ⌘ +C -C -左 ⌘")
        session.selectedID = vm.persisted.macros[0].id
        session.plannedMode = .holdLoop
        session.chooseTrigger(in: vm)
        wait(0.2)
        // F6 on the keyboard itself. An input method may take it from a window in the background; then the picture
        // has to do.
        press(.keyDown, 97); press(.keyUp, 97)
        if session.isChoosingTrigger {
            print("  F6 was taken by the input method, clicking it instead")
            click(6)
        }
        wait(0.2)
        func bound() -> [String] { vm.persisted.macros.indices.map { i in vm.triggers(ofMacroAt: i).map { "\($0.key):\($0.value.shortDescription)" }.joined(separator: " ") } }
        print("  triggers: \(bound())")
        if vm.triggers(ofMacroAt: 0).map(\.key) != [6] || vm.triggers(ofMacroAt: 0).first?.value != .macro(index: 0, mode: .holdLoop) { wrong.append("macro page: F6 does not play macro 1") }
        if vm.triggers(ofMacroAt: 1).map(\.key) != [13] { wrong.append("macro page: Insert does not play macro 2") }
        var isDone = false
        Task { await vm.writeMacros(); isDone = true }
        while !isDone { wait(0.05) }
        if vm.deviceState.normalLayer[13]?.macroTrigger?.index != 1 || vm.deviceState.normalLayer[6]?.macroTrigger?.index != 0 { wrong.append("macro page: the triggers were not written") }
        if vm.draft[.normal, 13] != nil || vm.draft[.normal, 20] == nil { wrong.append("macro page: wrote the wrong pending changes") }

        // Deleting the last, the first and the only macro while each is on screen. The window has to draw
        // itself after every step, which is where a view still holding on to the old one would crash.
        func delete(_ position: Int, leaves next: Int?) {
            session.stop()
            session.selectedID = vm.persisted.macros[position].id
            wait(0.4)
            let expected = next.map { vm.persisted.macros[$0].id }
            session.delete(vm.persisted.macros[position].id, from: vm)
            wait(0.4)
            print("  deleted macro \(position + 1), \(vm.persisted.macros.count) left")
            if session.selectedID != expected { wrong.append("macro page: deleting macro \(position + 1) shows the wrong one next") }
        }
        session.addMacro(to: vm)
        for key in [36, 37] { click(key) }
        delete(2, leaves: 1)
        delete(0, leaves: 1)
        print("  triggers after deleting macro 1: \(bound())")
        if vm.triggers(ofMacroAt: 0).map(\.key) != [13] || vm.effectiveValue(layer: .normal, index: 6) != S99LayoutData.defaultValue(layer: .normal, index: 6) {
            wrong.append("macro page: keys did not follow their macros")
        }
        delete(0, leaves: nil)
        click(52)
        expect("click on F after deleting everything", "+F -F")
        vm.persisted.macros[0].events = []
        wait(0.3)
        return wrong
    }

    /// The sliding glass: a click chooses, and so does dragging it along.
    private static func runOnThePicker() -> [String] {
        final class Choice: ObservableObject { @Published var value = 0 }
        struct Host: View {
            @ObservedObject var choice: Choice
            var body: some View { PillPicker(options: [(0, "一一"), (1, "二二"), (2, "三三")], selection: $choice.value).frame(width: 300, height: 60) }
        }
        let choice = Choice()
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 300, height: 60), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Host(choice: choice))
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        wait(0.5)
        func send(_ type: NSEvent.EventType, _ x: CGFloat) {
            if let event = NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: 30), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 3000, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
            ) { window.sendEvent(event) }
            wait(0.03)
        }
        var wrong: [String] = []
        send(.leftMouseDown, 150); send(.leftMouseUp, 150)
        wait(0.4)
        if choice.value != 1 { wrong.append("picker: a click chose \(choice.value) instead of 1") }
        send(.leftMouseDown, 150)
        for x in stride(from: 155.0, through: 205, by: 5) { send(.leftMouseDragged, x) }
        send(.leftMouseUp, 205)
        wait(0.4)
        print("  picker after a click and a drag: \(choice.value)")
        if choice.value != 2 { wrong.append("picker: dragging chose \(choice.value) instead of 2") }
        return wrong
    }

    /// The picture grows under a pointer that does not move, as when the sidebar folds away: the outline has to go along.
    /// The window is put where the pointer is, and lets every real click through.
    private static func runUnderAStillPointer() -> [String] {
        guard let start = S99ArtworkGeometry.keycap(52) else { return ["no key 52"] }
        let art = S99ArtworkGeometry.size, small: CGFloat = 0.4, large: CGFloat = 0.46
        let size = NSSize(width: art.width * large, height: art.height * large), pointer = NSEvent.mouseLocation
        let spot = CGPoint(x: start.base.midX * small, y: start.base.midY * small)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: pointer.x - spot.x, y: pointer.y - size.height + spot.y), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        let sensor = KeySensorView()
        sensor.frame = NSRect(origin: .zero, size: size)
        window.contentView = sensor
        window.ignoresMouseEvents = true
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        sensor.scale = small
        wait(0.1)
        if let event = NSEvent.mouseEvent(
            with: .mouseMoved, location: NSPoint(x: spot.x, y: size.height - spot.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 4000, clickCount: 0, pressure: 0
        ) { sensor.mouseMoved(with: event) }
        guard let before = sensor.outlined else { return ["hover: no outline on the key under the pointer"] }
        sensor.scale = large
        wait(0.3)
        let now = sensor.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let expected = S99ArtworkGeometry.keycaps.first { $0.hitRect.contains(CGPoint(x: now.x / large, y: now.y / large)) }
            .map { $0.base.applying(CGAffineTransform(scaleX: large, y: large)).insetBy(dx: 0.6, dy: 0.6) }
        print("  outline under a still pointer: \(before.integral) then \(sensor.outlined.map { "\($0.integral)" } ?? "none")")
        switch (sensor.outlined, expected) {
        case (nil, nil): return []
        case let (drawn?, wanted?) where abs(drawn.midX - wanted.midX) < 1 && abs(drawn.midY - wanted.midY) < 1 && abs(drawn.width - wanted.width) < 1: return []
        default: return ["hover: outline at \(String(describing: sensor.outlined)), expected \(String(describing: expected))"]
        }
    }

    private static func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
}
#endif
