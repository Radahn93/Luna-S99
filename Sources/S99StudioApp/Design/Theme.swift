import SwiftUI
import AppKit
import S99Core

/// Colours taken from the Ranni keycaps: moonlit ice for what is chosen, old gold for the marks of pending changes.
enum Theme {
    static let ice = Color(red: 0.66, green: 0.88, blue: 1.0)
    /// Text on ice.
    static let onIce = Color(red: 0.03, green: 0.07, blue: 0.20)
    static let iceDeep = Color(red: 0.36, green: 0.62, blue: 1.0)
    static let gold = Color(red: 0.98, green: 0.80, blue: 0.47)

    /// Accent with enough contrast for text and controls in both appearances.
    static let accent = dynamic(light: (0.17, 0.40, 0.92), dark: (0.60, 0.80, 1.0))
    static let pending = dynamic(light: (0.66, 0.42, 0.04), dark: (0.98, 0.80, 0.47))

    private static let skyTop = (light: (CGFloat(0.945), CGFloat(0.952), CGFloat(0.990)), dark: (CGFloat(0.098), CGFloat(0.152), CGFloat(0.285)))
    private static let skyBottom = (light: (CGFloat(0.925), CGFloat(0.958), CGFloat(0.988)), dark: (CGFloat(0.045), CGFloat(0.068), CGFloat(0.158)))
    static let stageTop = dynamic(light: skyTop.light, dark: skyTop.dark)
    static let stageBottom = dynamic(light: skyBottom.light, dark: skyBottom.dark)

    /// The sky of one particular appearance, whichever is active.
    static func stageColors(dark: Bool) -> [Color] {
        [dark ? skyTop.dark : skyTop.light, dark ? skyBottom.dark : skyBottom.light].map { Color(red: $0.0, green: $0.1, blue: $0.2) }
    }
    /// On the white circle of a control that is on.
    static let controlSymbol = Color(nsColor: .systemBlue)
    static let moonlight = dynamic(light: (1.0, 1.0, 1.0), dark: (0.42, 0.56, 0.86))
    /// Behind the chosen row of a list.
    static let chosenRow = dynamic(light: (0.855, 0.910, 0.995), dark: (0.275, 0.385, 0.545))
    static let chosenRowText = dynamic(light: (0.16, 0.30, 0.74), dark: (1, 1, 1))
    /// Bars along the time of a macro, taking turns from lane to lane.
    static let bar = dynamic(light: (0.70, 0.79, 0.96), dark: (0.36, 0.48, 0.70))
    static let barOdd = dynamic(light: (0.78, 0.79, 0.96), dark: (0.36, 0.42, 0.64))
    static let playLine = dynamic(light: (0.17, 0.40, 0.92), dark: (0.55, 0.88, 1.0))
    static let warning = dynamic(light: (0.72, 0.42, 0.0), dark: (0.98, 0.72, 0.16))

    private static func dynamic(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

extension Color {
    init(_ rgb: S99RGBColor) {
        self.init(.sRGB, red: Double(rgb.r) / 255, green: Double(rgb.g) / 255, blue: Double(rgb.b) / 255)
    }

    var s99RGB: S99RGBColor {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        func byte(_ v: CGFloat) -> UInt8 { UInt8(min(255, max(0, (v * 255).rounded()))) }
        return S99RGBColor(r: byte(c.redComponent), g: byte(c.greenComponent), b: byte(c.blueComponent))
    }
}

/// The night sky the keyboard floats in. It runs under the sidebar and toolbar so the glass has
/// something to refract.
struct StageBackground: View {
    /// Two faint sparkles above the keyboard, in the light look only.
    var sparkles = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.stageTop, Theme.stageBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(
                colors: [Theme.moonlight.opacity(scheme == .dark ? 0.62 : 0.6), Theme.moonlight.opacity(scheme == .dark ? 0.18 : 0.2), .clear],
                center: UnitPoint(x: 0.57, y: 0), startRadius: 0, endRadius: 560
            )
            RadialGradient(
                colors: [Theme.moonlight.opacity(scheme == .dark ? 0.10 : 0.3), .clear],
                center: UnitPoint(x: 0.05, y: 0.95), startRadius: 0, endRadius: 520
            )
            if scheme == .dark {
                Stars()
            } else if sparkles {
                GeometryReader { geo in
                    ForEach([CGPoint(x: 0.24, y: 0.104), CGPoint(x: 0.898, y: 0.100)], id: \.x) { place in
                        Image(systemName: "sparkle").font(.system(size: 10)).foregroundStyle(.white)
                            .position(x: geo.size.width * place.x, y: geo.size.height * place.y)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private struct Stars: View {
        var body: some View {
            Canvas { context, size in
                var seed: UInt64 = 0x5339_39
                func next() -> Double {
                    seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                    return Double(seed >> 33) / Double(1 << 31)
                }
                for _ in 0..<70 {
                    let r = 0.35 + next() * 0.75
                    let p = CGPoint(x: next() * size.width, y: pow(next(), 1.5) * size.height)
                    let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                    context.fill(dot, with: .color(.white.opacity(0.10 + next() * 0.38)))
                }
            }
        }
    }
}

// MARK: - Liquid Glass with a material fallback before macOS 26

extension View {
    @ViewBuilder
    func glassSurface<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint.opacity(0.25)) }
                    shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            }
        }
    }

    func glassPanel(cornerRadius: CGFloat = 24) -> some View {
        glassSurface(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// The panel below the keyboard: glass with a little of the night's blue, so that it does not turn grey.
    func mainPanel() -> some View { modifier(MainPanel()) }

    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            // An inherited tint would fill plain glass too and make every button look like the main one.
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass).tint(nil as Color?) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }

    /// Lets the stage show through behind the title bar.
    @ViewBuilder
    func clearWindowToolbar() -> some View {
        if #available(macOS 15.0, *) {
            toolbarBackgroundVisibility(.hidden, for: .windowToolbar).background(ClearTitlebar())
        } else {
            background(ClearTitlebar())
        }
    }
}

private struct MainPanel: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content
            .clipShape(shape)
            // A sheet of its own behind the content: glass around it is composed anew for every change inside.
            .background {
                Color.clear.glassSurface(shape)
                shape.fill(scheme == .dark ? Color(red: 0.36, green: 0.50, blue: 0.78).opacity(0.17) : Color.white.opacity(0.35))
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
    }
}

/// Pages without a scroll view otherwise get an opaque strip behind the toolbar.
private struct ClearTitlebar: NSViewRepresentable {
    final class Probe: NSView {
        private var tokens: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            _ = Self.clearStripsFromTheStart
            // The full-screen title bar appears and rebuilds itself whenever AppKit likes, so it is checked after every update.
            tokens = [NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification, NSWindow.didUpdateNotification].map {
                NotificationCenter.default.addObserver(forName: $0, object: window, queue: .main) { [weak window] _ in
                    MainActor.assumeIsolated { if let window { Self.clearFullScreenBar(of: window) } }
                }
            }
        }

        /// The way into full screen is animated with a picture of the finished bar, taken before anyone hears about the bar.
        /// So the strips have to be clear from the moment they are put into it.
        private static let clearStripsFromTheStart: Void = {
            let moved = #selector(NSView.viewDidMoveToWindow)
            guard let strip = NSClassFromString("NSTitlebarBackgroundView"), strip.isSubclass(of: NSView.self), let method = class_getInstanceMethod(strip, moved) else { return }
            typealias Moved = @convention(c) (NSView, Selector) -> Void
            let original = unsafeBitCast(method_getImplementation(method), to: Moved.self)
            let clear: @convention(block) (NSView) -> Void = { view in
                original(view, moved)
                if view.window?.className.contains("ToolbarFullScreen") == true { view.alphaValue = 0 }
            }
            class_replaceMethod(strip, moved, imp_implementationWithBlock(clear), method_getTypeEncoding(method))
        }()

        /// In full screen macOS moves the title bar into a window of its own and paints a strip there, one piece over the
        /// sidebar and one over the rest, whatever this window asks for. Without them the sidebar and the sky reach the top
        /// of the screen as they do in a window. If a later macOS builds the bar differently, nothing is found and it stays as it is.
        private static func clearFullScreenBar(of window: NSWindow) {
            guard window.styleMask.contains(.fullScreen), let bars = window.childWindows?.filter({ $0.className.contains("ToolbarFullScreen") }) else { return }
            func strips(in view: NSView, _ depth: Int = 0) -> [NSView] {
                if view.className.contains("TitlebarBackground") { return [view] }
                return depth < 4 ? view.subviews.flatMap { strips(in: $0, depth + 1) } : []
            }
            for bar in bars {
                guard let content = bar.contentView?.superview ?? bar.contentView else { continue }
                for strip in strips(in: content) where strip.alphaValue != 0 { strip.alphaValue = 0 }
                softenLowerEdge(of: content)
            }
        }

        /// The bar's window ends just below the glass buttons and would cut their shadows off in a straight line.
        private static func softenLowerEdge(of view: NSView) {
            guard let layer = view.layer, layer.bounds.height > 0 else { return }
            let fade = layer.mask as? CAGradientLayer ?? CAGradientLayer()
            guard layer.mask !== fade || fade.frame != layer.bounds else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fade.frame = layer.bounds
            fade.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)]
            fade.locations = [0, NSNumber(value: 7 / layer.bounds.height)]
            fade.startPoint = CGPoint(x: 0.5, y: layer.contentsAreFlipped() ? 1 : 0)
            fade.endPoint = CGPoint(x: 0.5, y: layer.contentsAreFlipped() ? 0 : 1)
            layer.mask = fade
            CATransaction.commit()
        }

        private func stopObserving() {
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
        }

        deinit { stopObserving() }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

/// Groups nearby glass so shapes sample one backdrop and can merge.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// The drop of Liquid Glass that marks what is chosen in a row.
struct GlassThumb: View {
    var isLifted = false
    var isTinted = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if #available(macOS 26.0, *) {
            // Nothing painted on top: gradients and bright rims of our own look like the glossy buttons of old.
            // An even tint and hairline set the glass off from the row it lies on, the rest is up to the system.
            Capsule()
                .fill(isTinted ? Theme.ice.opacity(isLifted ? 0.72 : 0.94) : .white.opacity(scheme == .dark ? (isLifted ? 0.10 : 0.17) : (isLifted ? 0.45 : 0.8)))
                .glassEffect(.clear.interactive(), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(scheme == .dark ? 0.20 : 0.9), lineWidth: 0.7))
                .shadow(color: .black.opacity(isLifted ? 0.26 : scheme == .dark ? 0.20 : 0.12), radius: isLifted ? 9 : 3, y: isLifted ? 4 : 1)
        } else {
            Capsule().fill(isTinted ? Theme.ice : Color.primary.opacity(0.13))
        }
    }
}

/// A row of mutually exclusive choices. The glass slides to the one clicked and can be dragged along.
struct PillPicker<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    /// For places that are not on a glass panel already.
    var hasOwnGlass = false
    /// An icy glass that stands out more, for the choice that decides what a panel is about.
    var isTinted = false
    @State private var frames: [Value: CGRect] = [:]
    /// Where the pointer holds the glass.
    @State private var dragged: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    private static var space: String { "pills" }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let active = option.value == shown
                Button { choose(option.value) } label: {
                    Text(option.title)
                        .font(.body.weight(active ? .semibold : .regular))
                        .foregroundStyle(active ? (isTinted ? Theme.onIce : Color.primary) : Color.secondary)
                        .fixedSize()
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background(GeometryReader { geo in
                    Color.clear.onChange(of: geo.frame(in: .named(Self.space)), initial: true) { frames[option.value] = $1 }
                })
                .accessibilityAddTraits(option.value == selection ? .isSelected : [])
            }
        }
        .background(alignment: .topLeading) { thumb }
        .padding(3)
        .background { track }
        .coordinateSpace(name: Self.space)
        .simultaneousGesture(drag)
        .opacity(isEnabled ? 1 : 0.5)
        .animation(motion, value: selection)
        // A label given to the picker names the group and leaves the choices their own names.
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var thumb: some View {
        if let frame = frames[shown] {
            let centre = dragged.map(clamped) ?? frame.midX
            GlassThumb(isLifted: dragged != nil, isTinted: isTinted)
                .frame(width: frame.width, height: frame.height)
                .scaleEffect(dragged == nil ? 1 : 1.08)
                // The frames are measured from the edge of the track, 3 points further out.
                .offset(x: centre - frame.width / 2 - 3)
                .animation(motion, value: shown)
                .animation(motion, value: dragged == nil)
        }
    }

    @ViewBuilder
    private var track: some View {
        if hasOwnGlass {
            Color.clear.glassSurface(Capsule())
        } else {
            Capsule().fill(Color.primary.opacity(0.06)).overlay(Capsule().strokeBorder(Color.primary.opacity(0.07)))
        }
    }

    private var motion: Animation? { reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.28) }

    /// While dragging, the choice under the glass.
    private var shown: Value {
        guard let dragged else { return selection }
        return options.min { abs((frames[$0.value]?.midX ?? .infinity) - dragged) < abs((frames[$1.value]?.midX ?? .infinity) - dragged) }?.value ?? selection
    }

    private func clamped(_ x: CGFloat) -> CGFloat {
        guard let first = options.first.flatMap({ frames[$0.value] }), let last = options.last.flatMap({ frames[$0.value] }) else { return x }
        return min(max(x, first.midX), last.midX)
    }

    private func choose(_ value: Value) {
        guard value != selection else { return }
        withAnimation(motion) { selection = value }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { gesture in if isEnabled { dragged = gesture.location.x } }
            .onEnded { _ in
                let target = shown
                withAnimation(motion) { dragged = nil }
                choose(target)
            }
    }
}

extension ToolbarContent {
    /// The control brings its own glass, so the toolbar should not put another piece under it.
    @ToolbarContentBuilder
    func withoutSharedGlass() -> some ToolbarContent {
        if #available(macOS 26.0, *) { sharedBackgroundVisibility(.hidden) } else { self }
    }
}
