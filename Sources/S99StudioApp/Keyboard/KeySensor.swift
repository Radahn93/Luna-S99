import SwiftUI
import AppKit
import S99Core

/// One sheet over the picture that knows which key is under the pointer.
///
/// Ninety-nine SwiftUI buttons did the same but had to be gone through again on every click. Plain AppKit
/// also answers the first click after coming back from another app, and draws the hover outline by itself.
struct KeySensor: NSViewRepresentable {
    let scale: CGFloat
    let selection: Int?
    let details: [Int: String]
    /// Called with nil for a click between the keys.
    let tap: (Int?) -> Void

    func makeNSView(context: Context) -> KeySensorView { KeySensorView() }

    func updateNSView(_ view: KeySensorView, context: Context) {
        view.scale = scale
        view.details = details
        view.tap = tap
        view.selection = selection
    }
}

final class KeySensorView: NSView, NSViewToolTipOwner {
    var details: [Int: String] = [:]
    var tap: (Int?) -> Void = { _ in }
    var scale: CGFloat = 0 { didSet { if scale != oldValue { layOutToolTips(); followPointer() } } }
    var selection: Int? { didSet { if selection != oldValue { showOutline() } } }

    private var hovered: Int? { didSet { if hovered != oldValue { showOutline() } } }
    private var pressed: Int??
    private let outline = CAShapeLayer()
    private lazy var elements = S99LayoutData.keys.map { KeyElement(key: $0.index, name: $0.name, view: self) }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        outline.fillColor = NSColor.white.withAlphaComponent(0.13).cgColor
        outline.strokeColor = NSColor(Theme.ice).withAlphaComponent(0.85).cgColor
        outline.lineWidth = 1.2
        outline.opacity = 0
        layer?.addSublayer(outline)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Pointer

    override func mouseDown(with event: NSEvent) { pressed = .some(key(for: event)) }

    override func mouseUp(with event: NSEvent) {
        // Sliding off a key before letting go takes the click back, as with any button.
        if let down = pressed, down == key(for: event) { tap(down) }
        pressed = nil
    }

    override func mouseMoved(with event: NSEvent) { hovered = key(for: event) }
    override func mouseEntered(with event: NSEvent) { hovered = key(for: event) }
    override func mouseExited(with event: NSEvent) { hovered = nil }

    /// The picture can grow or move under a pointer that stays where it is, for instance when the sidebar folds away.
    private func followPointer() {
        guard hovered != nil else { return }
        // Once the new layout is in place; the outline must not wait at the old spot until then.
        hovered = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            let point = self.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if self.bounds.contains(point) { self.hovered = self.key(at: point) }
        }
    }

    private func key(for event: NSEvent) -> Int? { key(at: convert(event.locationInWindow, from: nil)) }

    private func key(at point: CGPoint) -> Int? {
        guard scale > 0 else { return nil }
        let spot = CGPoint(x: point.x / scale, y: point.y / scale)
        return S99ArtworkGeometry.keycaps.first { $0.hitRect.contains(spot) }?.index
    }

    private func showOutline() {
        CATransaction.begin()
        defer { CATransaction.commit() }
        if let hovered, hovered != selection, let cap = S99ArtworkGeometry.keycap(hovered) {
            // Appears on the new key instead of flying over from the old one.
            CATransaction.setDisableActions(true)
            let rect = cap.base.applying(CGAffineTransform(scaleX: scale, y: scale)).insetBy(dx: 0.6, dy: 0.6)
            outline.path = KeyboardArtwork.capShape(scale: scale).path(in: rect).cgPath
            outline.contentsScale = window?.backingScaleFactor ?? 2
            outline.opacity = 1
        } else {
            CATransaction.setAnimationDuration(0.12)
            outline.opacity = 0
        }
    }

    #if DEBUG
    /// Where the hover outline is drawn, for the click check.
    var outlined: CGRect? { outline.opacity == 0 ? nil : outline.path?.boundingBox }
    #endif

    // MARK: - Tool tips and assistive apps

    private func layOutToolTips() {
        removeAllToolTips()
        for cap in S99ArtworkGeometry.keycaps {
            addToolTip(frame(of: cap), owner: self, userData: UnsafeMutableRawPointer(bitPattern: cap.index + 1))
        }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        let key = Int(bitPattern: data) - 1, name = S99LayoutData.byIndex[key]?.name ?? ""
        return details[key].map { "\(name) → \($0)" } ?? name
    }

    fileprivate func frame(of cap: S99KeycapGeometry) -> CGRect { cap.hitRect.applying(CGAffineTransform(scaleX: scale, y: scale)) }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "VGN S99 键盘" }
    override func accessibilityChildren() -> [Any]? { elements }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        guard let window else { return self }
        let index = key(at: convert(window.convertPoint(fromScreen: point), from: nil))
        return elements.first { $0.key == index } ?? self
    }
}

/// One key as VoiceOver and other assistive apps see it.
private final class KeyElement: NSAccessibilityElement {
    let key: Int
    private let name: String
    private weak var view: KeySensorView?

    init(key: Int, name: String, view: KeySensorView) {
        self.key = key
        self.name = name
        self.view = view
        super.init()
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { name }
    override func isAccessibilityEnabled() -> Bool { true }
    override func accessibilityParent() -> Any? { view }
    override func accessibilityValue() -> Any? { MainActor.assumeIsolated { view?.details[key] } }
    override func isAccessibilitySelected() -> Bool { MainActor.assumeIsolated { view?.selection == key } }
    override func accessibilityFrame() -> NSRect {
        MainActor.assumeIsolated {
            guard let view, let cap = S99ArtworkGeometry.keycap(key) else { return .zero }
            return NSAccessibility.screenRect(fromView: view, rect: view.frame(of: cap))
        }
    }
    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated { view?.tap(key) }
        return true
    }
}
