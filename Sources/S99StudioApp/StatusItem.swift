import SwiftUI
import AppKit
import Combine
import S99Core

/// The icon in the menu bar and the panel that drops down from it.
///
/// SwiftUI's MenuBarExtra always lays its own plate under the content. Control Center has none, and neither
/// should this, hence a plain status item with a clear panel.
@MainActor
final class StatusItem: NSObject {
    private let vm: AppViewModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private(set) var panel: NSPanel?
    /// The softened piece of desktop under the glass.
    private(set) var blur: NSPanel?
    private var monitors: [Any] = []
    private var watch: AnyCancellable?

    init(vm: AppViewModel) {
        self.vm = vm
        super.init()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        item.button?.imagePosition = .imageLeading
        update()
        // Published values change right after this fires, so look again on the next turn.
        watch = vm.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.update() }
    }

    private func update() {
        guard let button = item.button else { return }
        let isConnected = vm.deviceState.connectionMode != .disconnected
        let symbol = isConnected ? "keyboard" : "keyboard.badge.ellipsis"
        if button.image?.accessibilityDescription != symbol { button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: symbol) }
        let percent = vm.persisted.showBatteryPercentInMenuBar ? vm.deviceState.batteryPercent : nil
        let title = percent.map { "\($0)%" } ?? ""
        if button.title != title {
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.title = title
        }
        button.setAccessibilityLabel("Luna" + (percent.map { "，电量 \($0)%" } ?? ""))
    }

    #if DEBUG
    var whereabouts: String { "\(item.button?.window?.frame ?? .zero), visible \(item.isVisible)" }
    #endif

    @objc func toggle() { panel == nil ? open() : close() }

    private func open() {
        guard let button = item.button, let bar = button.window else { return }
        let content = NSHostingView(rootView: MenuBarPanel(vm: vm) { [weak self] in self?.close() })
        let size = content.fittingSize
        let anchor = bar.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (bar.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(anchor.midX - size.width / 2, screen.minX + 4), screen.maxX - size.width - 4)

        // The pieces themselves start 8 points below the menu bar.
        let frame = NSRect(x: x, y: anchor.minY - size.height + MenuBarPanel.margin - 8, width: size.width, height: size.height)

        // A window of its own that lets clicks through, so that pressing beside the glass still closes it.
        // It ends at the menu bar and stays beneath it.
        var around = frame.insetBy(dx: MenuBarPanel.margin - DesktopBlur.feather, dy: MenuBarPanel.margin - DesktopBlur.feather)
        around.size.height = anchor.minY - around.minY
        let blur = Self.clearPanel(around)
        blur.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        blur.ignoresMouseEvents = true
        blur.contentView = DesktopBlur()
        let panel = Self.clearPanel(frame)
        panel.contentView = content
        panel.onCancel = { [weak self] in self?.close() }
        blur.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.16
            blur.animator().alphaValue = 1
            panel.animator().alphaValue = 1
        }
        self.blur = blur
        self.panel = panel
        // The button lets go of its highlight when the click ends.
        DispatchQueue.main.async { button.highlight(true) }

        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in MainActor.assumeIsolated { self?.close() } },
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, event.window !== self.panel, event.window !== self.item.button?.window else { return }
                    self.close()
                }
                return event
            }
        ].compactMap { $0 }
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        item.button?.highlight(false)
        let windows = [panel, blur].compactMap { $0 }
        panel = nil
        blur = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            windows.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: { windows.forEach { $0.close() } })
    }

    private static func clearPanel(_ frame: NSRect) -> Panel {
        let panel = Panel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.alphaValue = 0
        return panel
    }

    private final class Panel: NSPanel {
        var onCancel: () -> Void = {}
        override var canBecomeKey: Bool { true }
        /// Escape.
        override func cancelOperation(_ sender: Any?) { onCancel() }
    }
}

/// Softens the desktop behind the glass: most in the middle, less and less towards the edges, colours kept.
///
/// The public materials cannot do this, they turn whatever lies behind them into an even grey. The layer used here is
/// the one those materials are made of. It is looked up by name; should a system lack it, a material stands in.
final class DesktopBlur: NSView {
    static let feather: CGFloat = 64
    /// Over which it sets in below the menu bar.
    private static let topFeather: CGFloat = 20
    private static let radius = 3.0

    private let backdrop: CALayer?
    private let dim = CALayer()

    init() {
        backdrop = Self.makeBackdrop()
        super.init(frame: .zero)
        wantsLayer = true
        if let backdrop {
            layer?.addSublayer(backdrop)
            dim.backgroundColor = CGColor(gray: 0, alpha: 0.18)
            dim.mask = CALayer()
            layer?.addSublayer(dim)
        } else {
            let material = NSVisualEffectView()
            material.material = .fullScreenUI
            material.state = .active
            material.autoresizingMask = [.width, .height]
            addSubview(material)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    private static func makeBackdrop() -> CALayer? {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
              let kind = NSClassFromString("CABackdropLayer") as? CALayer.Type, makeFilter("variableBlur") != nil else { return nil }
        let layer = kind.init()
        guard layer.responds(to: NSSelectorFromString("setWindowServerAware:")) else { return nil }
        // Look at what lies behind the window, not only at what is in it.
        layer.setValue(true, forKey: "windowServerAware")
        return layer
    }

    private static func makeFilter(_ type: String) -> NSObject? {
        let make = NSSelectorFromString("filterWithType:")
        guard let kind = NSClassFromString("CAFilter") as? NSObject.Type, kind.responds(to: make) else { return nil }
        return kind.perform(make, with: type)?.takeUnretainedValue() as? NSObject
    }

    override func layout() {
        super.layout()
        guard bounds.width > 1, bounds.height > 1 else { return }
        guard let backdrop, let blur = Self.makeFilter("variableBlur"), let mask = Self.mask(bounds.size) else {
            subviews.first?.frame = bounds
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blur.setValue(Self.radius, forKey: "inputRadius")
        blur.setValue(mask, forKey: "inputMaskImage")
        blur.setValue(true, forKey: "inputNormalizeEdges")
        backdrop.frame = bounds
        backdrop.filters = [blur]
        dim.frame = bounds
        dim.mask?.frame = bounds
        dim.mask?.contents = mask
        CATransaction.commit()
    }

    /// Opaque in the middle, and really nothing at the edges, or they would show as lines.
    private static func mask(_ size: CGSize) -> CGImage? {
        let width = Int(size.width), height = Int(size.height)
        func rise(_ x: CGFloat) -> CGFloat { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            // The first row is the top.
            let top = rise(CGFloat(y) / topFeather), below = max(0, CGFloat(y) - (size.height - 1 - feather))
            for x in 0..<width {
                let beside = max(0, feather - CGFloat(x), CGFloat(x) - (size.width - 1 - feather))
                pixels[(y * width + x) * 4 + 3] = UInt8(255 * top * rise(1 - hypot(beside, below) / feather))
            }
        }
        return CGDataProvider(data: Data(pixels) as CFData).flatMap {
            CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }
}
