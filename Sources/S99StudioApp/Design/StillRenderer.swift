#if DEBUG
import SwiftUI
import AppKit
import S99Core

/// Development aid: `S99Studio --render-stills <folder>` draws each page with sample data to PNG
/// files, without opening a window or touching the keyboard.
@MainActor
enum StillRenderer {
    nonisolated static var requestedDirectory: URL? {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--render-stills"), i + 1 < arguments.count else { return nil }
        return URL(fileURLWithPath: arguments[i + 1], isDirectory: true)
    }

    static func run(into directory: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let vm = AppViewModel(demo: true)
        let painted = AppViewModel(demo: true)
        painted.deviceState.lighting.mode = .customPerKey
        for key in S99LayoutData.keys where key.index % 3 != 0 {
            painted.deviceState.lighting.customPerKeyColors[key.index] = S99RGBColor.perKeyPalette[1 + key.index % 14]
        }

        let white = AppViewModel(demo: true)
        white.deviceState.lighting.mode = .constant
        white.deviceState.lighting.rainbowChroma = false
        white.deviceState.lighting.color = .white
        let typing = AppViewModel(demo: true)
        typing.persisted.macros = [
            S99MacroDefinition(name: "打招呼", events: [11, 8, 15, 15, 18, 44, 26, 18, 21, 15, 7].flatMap { usage in
                [true, false].map { S99MacroEvent(isKeyDown: $0, hidKeyCode: UInt8(usage), keyLabel: "") }
            }),
            S99MacroDefinition(name: "快速复制粘贴"), S99MacroDefinition(name: "宏 3")
        ]
        vm.setTrigger(ofMacroAt: 0, key: 13, mode: .repeatCount, repeatCount: 1)
        let choosing = MacroSession()
        choosing.chooseTrigger(in: typing)
        let blank = AppViewModel(demo: true)
        blank.persisted.macros = [S99MacroDefinition(name: "宏 1")]
        let lamps = AppViewModel(demo: true)
        lamps.showLampsForStill()
        lamps.deviceState.lighting.mode = .undercurrent

        // The same content as in the design drawings, for laying the two side by side.
        let design = AppViewModel(demo: true)
        design.deviceState.connectionMode = .dongle24G
        design.discardKeymapEdits()
        design.stageKey(layer: .normal, index: 52, value: .normalKey(hidUsage: 6, modifiers: 0x08))
        design.persisted.macEnhancement.engineEnabled = true
        let drawn = AppViewModel(demo: true)
        drawn.deviceState.connectionMode = .dongle24G
        drawn.discardKeymapEdits()
        for (i, pause) in [50, 100, 50, 100, 50, 100, 50, 100].enumerated() { drawn.persisted.macros[0].events[i].delayMs = UInt16(pause) }
        drawn.setTrigger(ofMacroAt: 0, key: 13, mode: .repeatCount, repeatCount: 1)
        let atHundred = MacroSession()
        atHundred.scrub(to: 100, in: drawn)
        atHundred.endScrub()
        let stepwise = AppViewModel(demo: true)
        stepwise.persisted.macroShowsSteps = true
        let several = AppViewModel(demo: true)
        several.stageKey(layer: .fn, index: 5, value: .normalKey(hidUsage: 6, modifiers: 0x08))
        several.stageKey(layer: .normal, index: 52, value: .normalKey(hidUsage: 25, modifiers: 0x08))

        // One change that can be written here and one that has to go along with its macro.
        let mixed = AppViewModel(demo: true)
        mixed.setTrigger(ofMacroAt: 0, key: 6, mode: .repeatCount, repeatCount: 1)
        let emptied = AppViewModel(demo: true), emptying = MacroSession()
        emptying.change(emptied.persisted.macros[0].id, in: emptied) { $0.events = [] }

        // Copying and pasting: as recorded, and with presses too short for their names.
        func pasting(_ times: [(UInt8, Bool, Int)]) -> AppViewModel {
            let vm = AppViewModel(demo: true)
            vm.persisted.macros = [S99MacroDefinition(name: "宏 1", events: times.enumerated().map { i, step in
                S99MacroEvent(isKeyDown: step.1, hidKeyCode: step.0, keyLabel: "", delayMs: UInt16(i + 1 < times.count ? times[i + 1].2 - step.2 : 15))
            })]
            return vm
        }
        let recorded = pasting([(227, true, 0), (6, true, 112), (227, false, 210), (6, false, 221), (227, true, 808), (25, true, 1031), (25, false, 1112), (227, false, 1130)])
        let short = pasting([(227, true, 0), (6, true, 112), (6, false, 127), (227, false, 210), (6, false, 221), (227, true, 808), (25, true, 1031), (25, false, 1046), (227, false, 1068)])

        let crowded = pasting([(4, true, 0), (4, false, 15), (5, true, 60), (5, false, 75), (43, true, 700), (43, false, 720), (40, true, 760), (40, false, 780), (75, true, 2400), (75, false, 2420), (225, true, 2900), (225, false, 2915)])

        let pages: [(String, MainWindowView)] = [
            ("macros-crowded", MainWindowView(vm: crowded, page: .macros, still: 1)),
            ("macros-recorded", MainWindowView(vm: recorded, page: .macros, still: 1)),
            ("macros-short", MainWindowView(vm: short, page: .macros, still: 1)),
            ("keymap-mixed", MainWindowView(vm: mixed, page: .keymap, selectedKey: 6, still: 0.95)),
            ("macros-emptied", MainWindowView(vm: emptied, page: .macros, still: 1, macros: emptying)),
            ("design-lighting", MainWindowView(vm: design, page: .lighting, still: 1.4)),
            ("design-keymap", MainWindowView(vm: design, page: .keymap, selectedKey: 52, still: 0.95, keymapCategory: .shortcuts)),
            ("design-overview", MainWindowView(vm: design, page: .overview, still: 1.4)),
            ("design-macros", MainWindowView(vm: drawn, page: .macros, still: 1, macros: atHundred)),
            ("macros-steps", MainWindowView(vm: stepwise, page: .macros, still: 1)),
            ("keymap-several", MainWindowView(vm: several, page: .keymap, selectedKey: 5, layer: .fn, still: 0.95, keymapCategory: .media)),
            ("overview", MainWindowView(vm: vm, page: .overview, still: 1.4)),
            ("keymap", MainWindowView(vm: vm, page: .keymap, selectedKey: 52, still: 0.42)),
            ("keymap-pending", MainWindowView(vm: vm, page: .keymap, selectedKey: 13, still: 0.95)),
            ("keymap-wide", MainWindowView(vm: vm, page: .keymap, selectedKey: 85, still: 0.35)),
            ("keymap-fn", MainWindowView(vm: vm, page: .keymap, selectedKey: 5, layer: .fn, still: 0.6)),
            ("lighting", MainWindowView(vm: vm, page: .lighting, still: 1.4)),
            ("lighting-bar", MainWindowView(vm: lamps, page: .lighting, still: 1.4, lightingTarget: .bar)),
            ("lighting-white", MainWindowView(vm: white, page: .lighting, still: 1.4)),
            ("lighting-paint", MainWindowView(vm: painted, page: .lighting, still: 1.4)),
            ("macros", MainWindowView(vm: vm, page: .macros, still: 1)),
            ("macros-typing", MainWindowView(vm: typing, page: .macros, still: 1)),
            ("macros-choosing", MainWindowView(vm: typing, page: .macros, still: 1, macros: choosing)),
            ("macros-blank", MainWindowView(vm: blank, page: .macros, still: 1)),
            ("performance", MainWindowView(vm: vm, page: .performance, still: 1)),
            ("mac", MainWindowView(vm: vm, page: .macEnhance, still: 1)),
            ("diagnostics", MainWindowView(vm: vm, page: .diagnostics, still: 1)),
            ("settings", MainWindowView(vm: vm, page: .settings, still: 1))
        ]
        let only = ProcessInfo.processInfo.environment["STILLS"]?.split(separator: ",").map(String.init)
        if only?.contains("effects") ?? true { writeEffectSheet(to: directory.appendingPathComponent("effects.png")) }
        if only?.contains("cards") ?? true { writeCardSheet(to: directory) }
        for strip in (ProcessInfo.processInfo.environment["MOTION"] ?? "").split(separator: " ") { writeMotionStrip(String(strip), to: directory) }
        if only?.contains("parts") ?? true {
            func part(_ name: String, _ size: NSSize, _ view: some View) {
                for look in [NSAppearance.Name.darkAqua, .aqua] {
                    write(ZStack { StageBackground(); view }, appearance: look, to: directory.appendingPathComponent("part-\(name)-\(look == .aqua ? "light" : "dark").png"), size: size, isBare: true)
                }
            }
            let capturing = KeySelection(52)
            capturing.capture { _ in }
            let panel = NSSize(width: 1032, height: 424)
            part("capturing", panel, KeymapPanel(vm: design, layer: .normal, selection: capturing).padding(.top, 20))
            capturing.stopCapture()
            part("search", panel, KeymapPanel(vm: typing, layer: .normal, selection: KeySelection(52), query: "复制").padding(.top, 20))
            part("search-combo", panel, KeymapPanel(vm: typing, layer: .normal, selection: KeySelection(52), query: "cmd shift k").padding(.top, 20))
            part("search-c", panel, KeymapPanel(vm: typing, layer: .normal, selection: KeySelection(52), query: "c").padding(.top, 20))
            part("pending", NSSize(width: 470, height: 280), PendingList(vm: several).glassPanel())
        }
        if only?.contains("showcase") ?? true {
            for (look, suffix) in [(NSAppearance.Name.darkAqua, ""), (.aqua, "-light")] {
                write(ShowcaseView(vm: design, still: 0.2, showsControls: false) {}, appearance: look, to: directory.appendingPathComponent("showcase\(suffix).png"), size: NSSize(width: 1586, height: 992), isBare: true)
                write(ShowcaseView(vm: design, still: 2.5) {}, appearance: look, to: directory.appendingPathComponent("showcase-controls\(suffix).png"), size: NSSize(width: 1586, height: 992), isBare: true)
            }
        }
        for (name, view) in pages where only?.contains(name) ?? true {
            for appearance in [NSAppearance.Name.darkAqua, .aqua] {
                write(view, appearance: appearance, to: directory.appendingPathComponent("\(name)-\(appearance == .aqua ? "light" : "dark").png"))
            }
        }
    }

    /// Every lighting preview at four moments, side by side.
    private static func writeEffectSheet(to url: URL) {
        let modes = S99LightingMode.allCases.filter { $0 != .off && $0 != .customPerKey }
        let sheet = VStack(alignment: .leading, spacing: 6) {
            ForEach(modes) { mode in
                HStack(spacing: 6) {
                    Text(mode.displayName).frame(width: 80, alignment: .leading)
                    ForEach([0.5, 1.1, 1.7, 2.3], id: \.self) { time in
                        var lighting = S99LightingState()
                        let _ = lighting.mode = mode
                        KeyboardStage(mode: .lighting, selection: .constant(nil), lighting: lighting, still: time)
                            .frame(width: 300, height: 113)
                    }
                }
            }
        }
        .padding(12)
        .background(Color(red: 0.05, green: 0.06, blue: 0.12))
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    /// All the small keyboards as they stand still, to see whether any two could be mistaken for each other.
    private static func writeCardSheet(to directory: URL) {
        let modes = S99LightingMode.gallery.filter { $0 != .customPerKey }
        for scheme in [ColorScheme.dark, .light] {
            let sheet = VStack(spacing: 16) {
                ForEach(0..<(modes.count + 5) / 6, id: \.self) { row in
                    HStack(spacing: 16) {
                        ForEach(modes.dropFirst(row * 6).prefix(6)) { mode in
                            var lighting = S99LightingState()
                            let _ = lighting.mode = mode
                            VStack(spacing: 8) {
                                EffectThumbnail(lighting: lighting, isPlaying: false).frame(width: 180)
                                Text(mode.displayName).font(.body.weight(.medium))
                            }
                        }
                    }
                }
            }
            .padding(20)
            .background(scheme == .dark ? Color(red: 0.09, green: 0.12, blue: 0.22) : Color(white: 0.97))
            .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: sheet)
            renderer.scale = 2
            guard let image = renderer.cgImage else { continue }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("cards-\(scheme == .dark ? "dark" : "light").png"))
        }
    }

    /// `MOTION="1,0,0.03,10 2,0,0.03,10,light"` in the environment: number of the effect, first moment, step, count. Frames of a small
    /// keyboard, to lay beside a recording.
    private static func writeMotionStrip(_ order: String, to directory: URL) {
        let parts = order.split(separator: ","), numbers = parts.compactMap { Double($0) }
        guard numbers.count == 4, let mode = S99LightingMode(rawValue: UInt8(numbers[0])) else { return }
        var lighting = S99LightingState()
        lighting.mode = mode
        lighting.speed = 4
        let isLight = parts.last == "light"
        let strip = HStack(spacing: 4) {
            ForEach(0..<Int(numbers[3]), id: \.self) { i in
                EffectThumbnail(lighting: lighting, isPlaying: false, moment: numbers[1] + Double(i) * numbers[2]).frame(width: 190)
            }
        }
        .padding(2)
        .background(isLight ? Color(white: 0.97) : Color(red: 0.09, green: 0.12, blue: 0.22))
        .environment(\.colorScheme, isLight ? .light : .dark)
        let renderer = ImageRenderer(content: strip)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("motion-\(mode.rawValue)-\(parts[1])\(isLight ? "-light" : "").png"))
    }

    /// `SIZE=980x700` in the environment shows the pages in a smaller window.
    nonisolated private static let usualSize: NSSize = {
        let parts = (ProcessInfo.processInfo.environment["SIZE"] ?? "").split(separator: "x").compactMap { Double($0) }
        return parts.count == 2 ? NSSize(width: parts[0], height: parts[1]) : NSSize(width: 1240, height: 820)
    }()

    /// - Parameter isBare: without a title bar
    private static func write(_ view: some View, appearance: NSAppearance.Name, to url: URL, size: NSSize = usualSize, isBare: Bool = false) {
        let window = StillWindow(
            contentRect: NSRect(origin: NSPoint(x: -6_000, y: 200), size: size),
            styleMask: isBare ? [.borderless] : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.appearance = NSAppearance(named: appearance)
        window.contentViewController = NSHostingController(rootView: view.environment(\.controlActiveState, .key)) // as if in front
        window.setContentSize(size)
        window.setFrameOrigin(NSPoint(x: -6_000, y: 200))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(1.1))
        window.makeFirstResponder(nil) // no text selected in the first field
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        defer { window.orderOut(nil) }

        // Liquid Glass is composited by the window server, so the view cannot draw itself into a
        // bitmap. A process may capture its own windows without the screen recording permission.
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        let includingWindow: UInt32 = 1 << 3, ignoreFraming: UInt32 = 1 << 0, bestResolution: UInt32 = 1 << 3
        guard let image = capture(.null, includingWindow, UInt32(window.windowNumber), ignoreFraming | bestResolution)?.takeRetainedValue() else {
            FileHandle.standardError.write(Data("could not capture \(url.lastPathComponent)\n".utf8))
            return
        }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    /// Stays where it is put instead of being pulled back onto a screen.
    private final class StillWindow: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
        override var canBecomeKey: Bool { true }
        // Drawn as if in front, without taking the focus away from whoever is working.
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        // What the buttons, the title bar and the glass ask before they pick their colours.
        @objc(hasKeyAppearance) func looksKey() -> Bool { true }
        @objc(hasMainAppearance) func looksMain() -> Bool { true }
        @objc(_hasActiveAppearance) func looksActive() -> Bool { true }
        @objc(_hasActiveAppearanceIgnoringKeyFocus) func looksActiveAnyway() -> Bool { true }
        @objc(_hasKeyAppearance) func looksKeyInside() -> Bool { true }
        @objc(_hasMainAppearance) func looksMainInside() -> Bool { true }
    }
}
#endif
