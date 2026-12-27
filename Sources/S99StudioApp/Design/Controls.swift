import SwiftUI
import AppKit

/// Categories in a row; a line under the chosen one slides along.
struct UnderlineTabs<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    /// Nil while something else, such as a search, decides what is shown.
    let selection: Value?
    let choose: (Value) -> Void
    @Namespace private var line
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let active = option.value == selection
                Button { withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.15)) { choose(option.value) } } label: {
                    Text(option.title)
                        .font(.body.weight(active ? .semibold : .regular))
                        .foregroundStyle(active ? Color.primary : Color.secondary)
                        .fixedSize()
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) {
                            if active { Capsule().fill(Theme.accent).frame(height: 2.5).padding(.horizontal, 7).matchedGeometryEffect(id: "line", in: line) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Words that act: no border, a soft ground while the pointer is over them.
struct QuietButtonStyle: ButtonStyle {
    var tint: Color?
    var isActive = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, tint: tint, isActive: isActive) }

    private struct Face: View {
        let configuration: Configuration
        let tint: Color?
        let isActive: Bool
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            configuration.label
                .font(.body)
                .foregroundStyle(tint ?? Color.primary)
                .padding(.horizontal, 10)
                .frame(minHeight: 28)
                .background(Color.primary.opacity(configuration.isPressed ? 0.16 : isActive ? 0.12 : isHovered && isEnabled ? 0.08 : 0), in: shape)
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.38)
                .onHover { isHovered = $0 }
                .animation(.easeOut(duration: 0.12), value: isHovered)
        }
    }
}

/// Opens a menu; reads as a filled capsule with an arrow.
struct MenuFace: View {
    let title: String

    var body: some View {
        HStack(spacing: 9) {
            Text(title).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }
        .font(.body)
        .padding(.horizontal, 13)
        .frame(height: 30)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// The quiet line between two parts of a panel.
struct Hairline: View {
    var isVertical = false

    var body: some View {
        Rectangle().fill(Color.primary.opacity(0.11)).frame(width: isVertical ? 1 : nil, height: isVertical ? nil : 1).accessibilityHidden(true)
    }
}

// MARK: - Keyboard above, panel below

/// Divides a page between the keyboard picture and its panel. The short bar between them can be dragged, and a double
/// click puts it back. On the overview there is nothing to divide: there the picture takes the width it can get.
struct BoardSplit<Board: View, Panel: View>: View {
    let isDivided: Bool
    /// Height of the board as a share of the page; nil for the usual one.
    let share: Double?
    var topMargin: CGFloat = 12
    let setShare: (Double?) -> Void
    @ViewBuilder let board: Board
    @ViewBuilder let panel: Panel

    /// Where the bar is being held. Kept here so that dragging does not go through the rest of the window.
    @State private var held: Double?
    @State private var start: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static var usualShare: Double { 0.37 }
    /// The keys can still be told apart and clicked at this height.
    static var smallestBoard: CGFloat { 150 }
    private static var smallestPanel: CGFloat { 300 }
    private static var gap: CGFloat { 42 }

    var body: some View {
        GeometryReader { room in
            let height = boardHeight(in: room.size)
            VStack(spacing: 0) {
                if !isDivided { Spacer(minLength: 0) }
                board
                    .frame(height: height)
                    .padding(.horizontal, 30)
                    .padding(.top, isDivided ? topMargin : 0)
                if isDivided {
                    handle(in: room.size, height: height)
                    panel
                } else {
                    panel.padding(.top, 20)
                    Spacer(minLength: 0)
                }
            }
            .frame(width: room.size.width, height: room.size.height)
        }
    }

    private func range(in room: CGSize) -> ClosedRange<CGFloat> {
        let widest = (room.width - 60) * KeyboardStage.proportion
        return Self.smallestBoard...max(Self.smallestBoard, min(widest, room.height - topMargin - Self.gap - Self.smallestPanel))
    }

    private func boardHeight(in room: CGSize) -> CGFloat {
        guard isDivided else { return max(Self.smallestBoard, min((room.width - 96) * KeyboardStage.proportion, room.height - 300)) }
        let range = range(in: room)
        return min(max(room.height * (held ?? share ?? Self.usualShare), range.lowerBound), range.upperBound)
    }

    private func handle(in room: CGSize, height: CGFloat) -> some View {
        SplitHandle(isHeld: held != nil)
            .frame(height: Self.gap)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .rowResizePointer()
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        // From where the board really is, which may be less than the share asks for.
                        let from = start ?? height / max(1, room.height)
                        start = from
                        held = Double(from) + drag.translation.height / max(1, room.height)
                    }
                    .onEnded { _ in
                        let range = range(in: room)
                        if let held { setShare(min(max(room.height * held, range.lowerBound), range.upperBound) / room.height) }
                        start = nil
                        held = nil
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.1)) { setShare(nil) } })
            .help("拖动调整键盘和面板的比例，双击还原")
            .accessibilityElement()
            .accessibilityLabel("键盘和面板的比例")
            .accessibilityValue("\(Int((height / max(1, room.height) * 100).rounded()))%")
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 0.04 : -0.04, range = range(in: room)
                setShare(min(max(height + room.height * step, range.lowerBound), range.upperBound) / room.height)
            }
    }
}

private struct SplitHandle: View {
    let isHeld: Bool
    @State private var isHovered = false

    var body: some View {
        Capsule()
            .fill(Color.primary.opacity(isHeld ? 0.85 : isHovered ? 0.65 : 0.42))
            .frame(width: isHeld || isHovered ? 54 : 44, height: 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.15), value: isHovered || isHeld)
    }
}

extension View {
    @ViewBuilder
    func rowResizePointer() -> some View {
        if #available(macOS 15.0, *) { pointerStyle(.rowResize) } else { modifier(PushedCursor(cursor: .resizeUpDown)) }
    }

    @ViewBuilder
    func columnResizePointer() -> some View {
        if #available(macOS 15.0, *) { pointerStyle(.columnResize) } else { modifier(PushedCursor(cursor: .resizeLeftRight)) }
    }
}

private struct PushedCursor: ViewModifier {
    let cursor: NSCursor
    @State private var isPushed = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                guard inside != isPushed else { return }
                isPushed = inside
                if inside { cursor.push() } else { NSCursor.pop() }
            }
            .onDisappear { if isPushed { NSCursor.pop() } }
    }
}

// MARK: - Scroller

extension View {
    /// Put on the content of a scroll view: a slim bar that stays in sight, without the wide gutter the system draws
    /// next to a mouse.
    func slimScroller() -> some View { background { SlimScrollerProbe().frame(width: 0, height: 0) } }
}

private struct SlimScrollerProbe: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            install()
            DispatchQueue.main.async { [weak self] in self?.install() }
        }

        func install() {
            guard let scroll = enclosingScrollView, !(scroll.verticalScroller is SlimScroller) else { return }
            scroll.scrollerStyle = .legacy
            scroll.verticalScroller = SlimScroller()
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.install() }
}

private final class SlimScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }
    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat { 12 }
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}
    override func draw(_ dirtyRect: NSRect) { drawKnob() }

    override func drawKnob() {
        guard knobProportion < 1 else { return }
        let knob = rect(for: .knob).insetBy(dx: 0, dy: 3), width: CGFloat = 5
        NSColor.labelColor.withAlphaComponent(hitPart == .knob ? 0.5 : 0.3).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.midX - width / 2, y: knob.minY, width: width, height: knob.height), xRadius: width / 2, yRadius: width / 2).fill()
    }
}

// MARK: - Sidebar rows

/// Switches off the grey the system puts behind the chosen row of the list around it; the rows draw their own.
struct PlainListSelection: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            clear()
            DispatchQueue.main.async { [weak self] in self?.clear() }
        }

        func clear() {
            var view: NSView? = superview
            while let current = view, !(current is NSTableView) { view = current.superview }
            guard let table = view as? NSTableView, table.selectionHighlightStyle != .none else { return }
            table.selectionHighlightStyle = .none
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.clear() }
}

extension View {
    /// Tells the development check where this lies. Does nothing in a release.
    func isCheckedAs(_ name: String) -> some View {
        #if DEBUG
        modifier(ClickCheck.Reported(name: name))
        #else
        self
        #endif
    }
}
