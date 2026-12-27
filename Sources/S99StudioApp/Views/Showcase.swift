import SwiftUI
import AppKit
import S99Core

/// The whole screen for the keyboard and nothing else, opened from the overview. It has a window of its own, apart from
/// the ordinary full screen, and nothing seen here is sent to the keyboard.
@MainActor
final class Showcase: NSObject, NSWindowDelegate {
    static let shared = Showcase()

    private(set) var window: NSWindow?
    private weak var origin: NSWindow?
    private var optionsBefore: NSApplication.PresentationOptions?

    func open(_ vm: AppViewModel) {
        guard window == nil, let screen = (NSApp.keyWindow ?? NSApp.mainWindow)?.screen ?? NSScreen.main else { return }
        origin = NSApp.keyWindow ?? NSApp.mainWindow
        let window = Stage(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.onEscape = { [weak self] in self?.close() }
        window.delegate = self
        window.isReleasedWhenClosed = false
        // It follows the appearance of the app like every other window.
        window.backgroundColor = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .black : NSColor(srgbRed: 0.92, green: 0.94, blue: 0.985, alpha: 1) }
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        window.contentView = NSHostingView(rootView: ShowcaseView(vm: vm) { [weak self] in self?.close() })
        window.setFrame(screen.frame, display: false)
        window.alphaValue = 0
        self.window = window
        window.makeKeyAndOrderFront(nil)
        // In full screen the menu bar is out of the way already, and AppKit does not let anyone change that.
        if !NSApp.presentationOptions.contains(.fullScreen) {
            optionsBefore = NSApp.presentationOptions
            NSApp.presentationOptions = [.hideDock, .hideMenuBar]
        }
        fade(window, to: 1) {}
    }

    func close() {
        guard let window else { return }
        self.window = nil
        if let optionsBefore { NSApp.presentationOptions = optionsBefore }
        optionsBefore = nil
        NSCursor.setHiddenUntilMouseMoves(false)
        fade(window, to: 0) { [weak self] in
            window.orderOut(nil)
            window.contentView = nil
            self?.origin?.makeKeyAndOrderFront(nil)
        }
    }

    private func fade(_ window: NSWindow, to alpha: CGFloat, then: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.32
            window.animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated(then) }
    }

    /// Without a title bar a window has to be told that it may take the keyboard.
    private final class Stage: NSWindow {
        var onEscape: () -> Void = {}
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
        override func cancelOperation(_ sender: Any?) { onEscape() }
        override func keyDown(with event: NSEvent) { if event.keyCode == 53 { onEscape() } }
        override func performClose(_ sender: Any?) { onEscape() }
        /// Command W, for which a window without a title bar has no button.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "w" { onEscape(); return true }
            return super.performKeyEquivalent(with: event)
        }
    }
}

struct ShowcaseView: View {
    /// Moonlight, what the keyboard is set to, or any of its effects.
    enum Light: Hashable { case moon, keyboard, effect(S99LightingMode) }

    @ObservedObject var vm: AppViewModel
    var still: Double?
    let close: () -> Void
    @State private var light: Light
    @State private var isPaused = false
    @State private var showsControls: Bool
    @State private var isOverControls = false
    @State private var isVisible = true
    @State private var hiding: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(vm: AppViewModel, still: Double? = nil, light: Light = .moon, showsControls: Bool = true, close: @escaping () -> Void) {
        self.vm = vm
        self.still = still
        self.close = close
        _light = State(initialValue: light)
        _showsControls = State(initialValue: showsControls)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ShowcaseSky()
                KeyboardStage(
                    mode: .showcase, selection: .constant(nil), lighting: lighting, isMoonlit: light == .moon, glow: light == .moon ? 0.95 : 0.7,
                    toggleCaps: {}, toggleNum: {}, still: still, isPaused: isPaused
                )
                .allowsHitTesting(false)
                .frame(width: min(geo.size.width * 0.8, geo.size.height * 0.62 / KeyboardStage.proportion))
                .position(x: geo.size.width / 2, y: geo.size.height * 0.495)
                controls
                    .opacity(showsControls ? 1 : 0)
                    .allowsHitTesting(showsControls)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, max(34, geo.size.height * 0.055))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: showsControls)
            }
        }
        .ignoresSafeArea()
        .environment(\.windowIsVisible, isVisible)
        .background(WindowVisibilityReader { isVisible = $0 })
        .onContinuousHover { phase in if case .active = phase { wake() } }
        .onAppear { if still == nil { wake() } }
        .onDisappear { hiding?.cancel() }
    }

    private var lighting: S99LightingState? {
        switch light {
        case .moon: return nil
        case .keyboard: return vm.deviceState.loaded.contains(.functionInfo) ? vm.deviceState.lighting : nil
        case .effect(let mode):
            var lighting = vm.deviceState.lighting
            lighting.mode = mode
            lighting.enabled = true
            lighting.brightness = max(3, lighting.brightness)
            return lighting
        }
    }

    // MARK: - Controls

    /// Everything comes back with the pointer and goes away when it rests.
    private func wake() {
        if !showsControls { showsControls = true }
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled, !isOverControls else { return }
            showsControls = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("灯光", selection: $light) {
                    Text("月光渐变").tag(Light.moon)
                    Text("键盘当前灯效").tag(Light.keyboard)
                    Divider()
                    ForEach(S99LightingMode.gallery.filter { $0 != .customPerKey }) { Text($0.displayName).tag(Light.effect($0)) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: { MenuFace(title: name) }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("展示的灯光")
            Button(isPaused ? "继续" : "暂停", systemImage: isPaused ? "play.fill" : "pause.fill") { isPaused.toggle() }
                .labelStyle(.iconOnly)
                .disabled(reduceMotion)
                .help(reduceMotion ? "系统打开了「减少动态效果」" : isPaused ? "继续" : "暂停")
            Text("只在这台 Mac 上预览").font(.callout).fixedSize().foregroundStyle(.secondary).padding(.horizontal, 6)
            Hairline(isVertical: true).frame(height: 20)
            Button { close() } label: {
                HStack(spacing: 7) {
                    Text("退出").fixedSize()
                    Text("esc").font(.caption2.weight(.medium)).fixedSize().padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Color.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
        }
        .buttonStyle(QuietButtonStyle())
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassSurface(Capsule())
        .onHover { isOverControls = $0; wake() }
    }

    private var name: String {
        switch light {
        case .moon: return "月光渐变"
        case .keyboard: return "键盘当前灯效"
        case .effect(let mode): return mode.displayName
        }
    }
}

/// Deep night with one beam of moonlight from above; few stars, so that the keyboard is the brightest thing around. In the
/// light appearance a pale morning, where it is the darkest.
private struct ShowcaseSky: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if scheme == .dark { night } else { morning }
    }

    private var morning: some View {
        GeometryReader { geo in
            let size = max(geo.size.width, geo.size.height)
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.875, green: 0.905, blue: 0.975), Color(red: 0.930, green: 0.948, blue: 0.990), Color(red: 0.845, green: 0.880, blue: 0.965)],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(colors: [.white, .white.opacity(0.55), .clear], center: UnitPoint(x: 0.55, y: -0.06), startRadius: 0, endRadius: size * 0.42)
                // The ground it stands on.
                RadialGradient(colors: [.white.opacity(0.75), .clear], center: UnitPoint(x: 0.5, y: 0.80), startRadius: 0, endRadius: size * 0.36)
                ForEach([(0.13, 0.17, 11.0), (0.24, 0.09, 8.0), (0.79, 0.075, 9.0), (0.90, 0.19, 12.0)], id: \.0) { x, y, points in
                    Image(systemName: "sparkle").font(.system(size: points)).foregroundStyle(.white).position(x: geo.size.width * x, y: geo.size.height * y)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var night: some View {
        GeometryReader { geo in
            let size = max(geo.size.width, geo.size.height)
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.012, green: 0.032, blue: 0.150), Color(red: 0.014, green: 0.046, blue: 0.170), Color(red: 0.001, green: 0.005, blue: 0.055)],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(
                    colors: [Color(red: 0.34, green: 0.47, blue: 0.71).opacity(0.95), Color(red: 0.20, green: 0.31, blue: 0.55).opacity(0.5), .clear],
                    center: UnitPoint(x: 0.55, y: -0.06), startRadius: 0, endRadius: size * 0.36
                )
                // What the keyboard throws back.
                RadialGradient(
                    colors: [Color(red: 0.07, green: 0.16, blue: 0.42).opacity(0.36), .clear],
                    center: UnitPoint(x: 0.5, y: 0.72), startRadius: 0, endRadius: size * 0.34
                )
                Canvas { context, size in
                    var seed: UInt64 = 0x5339_4C
                    func next() -> Double {
                        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                        return Double(seed >> 33) / Double(1 << 31)
                    }
                    for _ in 0..<44 {
                        let r = 0.4 + next() * 0.7, place = CGPoint(x: next() * size.width, y: next() * size.height * 0.23)
                        context.fill(Path(ellipseIn: CGRect(x: place.x - r, y: place.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.12 + next() * 0.45)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
