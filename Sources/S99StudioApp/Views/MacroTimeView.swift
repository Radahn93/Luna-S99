import SwiftUI
import S99Core

/// A macro along a ruler in milliseconds: the length of a bar is how long its key is held. The ends can be dragged,
/// and the play line runs over the bars while the picture above lights up.
struct MacroTimeView: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var session: MacroSession
    /// Handed over whole. Looking it up here would fail for the moment after it was deleted.
    let macro: S99MacroDefinition
    /// 1 fits the whole macro into the panel.
    let zoom: Double

    /// An end being dragged. The scale and the steps from before stay as they are until it is let go, or the bars would
    /// slip away under the pointer.
    private struct Drag { let event: UUID, events: [S99MacroEvent], time: Int, scale: Double; var shift = 0 }
    @State private var drag: Drag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rulerHeight: CGFloat = 38, leading: CGFloat = 20, trailing: CGFloat = 46
    static let zooms = 0.25...16.0

    var body: some View {
        let clock = S99MacroClock(macro.events), timeline = S99MacroTimeline(macro.events)
        GeometryReader { geo in
            let room = geo.size.width - Self.leading - Self.trailing
            let scale = drag?.scale ?? Self.fit(clock.total, into: room) * zoom
            let major = Self.step(for: scale)
            // To the next number on the ruler, and at least across the panel.
            let end = max(ceil(Double(clock.total) / major) * major, zoom < 1 || drag != nil ? floor(room / scale / major) * major : 0)
            let lane = min(54, max(24, (geo.size.height - Self.rulerHeight - 8) / CGFloat(max(1, timeline.laneCount))))
            let height = max(geo.size.height, Self.rulerHeight + lane * CGFloat(timeline.laneCount) + 8)
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        ruler(end: end, major: major, scale: scale, lanes: lane * CGFloat(timeline.laneCount))
                        // Behind the bars, whose names stay legible; what it touches lights up.
                        PlayLine(session: session, scale: scale, leading: Self.leading, top: Self.rulerHeight)
                            .frame(height: Self.rulerHeight + lane * CGFloat(timeline.laneCount) + 14, alignment: .top)
                        let captions = captions(timeline, clock: clock, scale: scale, end: Self.leading + end * scale + Self.trailing)
                        ForEach(timeline.presses) { press in
                            bar(press, clock: clock, scale: scale, lane: lane, caption: captions[press.id])
                        }
                    }
                    .frame(width: max(geo.size.width, Self.leading + end * scale + Self.trailing), height: height, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
                .scrollIndicators(.automatic)
                .onChange(of: zoom) { _, _ in proxy.scrollTo(PlayLine.anchor, anchor: .center) }
                .onChange(of: session.playing) { _, position in if position != nil { proxy.scrollTo(PlayLine.anchor, anchor: zoom > 1 ? .center : nil) } }
            }
        }
    }

    // MARK: - Scale

    private static func fit(_ total: Int, into room: CGFloat) -> Double {
        let total = Double(max(1, total)), room = Double(max(80, room))
        // The ruler ends on a round number, which must fit as well.
        let major = step(for: room / total)
        return room / (ceil(total / major) * major)
    }

    /// Milliseconds between two numbers on the ruler, about a finger's breadth apart or more.
    private static func step(for scale: Double) -> Double {
        let wanted = 84 / scale
        let size = pow(10, floor(log10(wanted)))
        return max(1, [1, 2, 5, 10].map { $0 * size }.first { $0 >= wanted } ?? 10 * size)
    }

    // MARK: - Ruler

    private func ruler(end: Double, major: Double, scale: Double, lanes: CGFloat) -> some View {
        Canvas { context, size in
            let line = Self.rulerHeight - 8, colour = Color.primary
            func x(_ time: Double) -> CGFloat { Self.leading + time * scale }
            context.fill(Path(CGRect(x: x(0), y: line, width: end * scale, height: 1)), with: .color(colour.opacity(0.22)))
            let parts = major * scale / 10 >= 7 && major >= 10 ? 10 : 5, count = Int((end / major * Double(parts)).rounded())
            for i in 0...max(1, count) {
                let isNumber = i % parts == 0, isHalf = parts == 10 && i % 5 == 0
                let height: CGFloat = isNumber ? 13 : isHalf ? 9 : 5
                context.fill(Path(CGRect(x: x(Double(i) * major / Double(parts)) - 0.5, y: line - height, width: 1, height: height)), with: .color(colour.opacity(isNumber ? 0.55 : 0.3)))
                guard isNumber else { continue }
                let time = Double(i / parts) * major
                context.fill(Path(CGRect(x: x(time) - 0.5, y: line, width: 1, height: lanes + 10)), with: .color(colour.opacity(0.09)))
                context.draw(
                    Text(time >= end - 0.5 ? "\(Int(time)) ms" : "\(Int(time))").font(.system(size: 12)).monospacedDigit().foregroundStyle(colour.opacity(0.8)),
                    at: CGPoint(x: x(time) + (time >= end - 0.5 ? 9 : 0), y: 8)
                )
            }
        }
        .contentShape(Rectangle().size(width: 100_000, height: Self.rulerHeight))
        .gesture(DragGesture(minimumDistance: 0).onChanged { session.scrub(to: ($0.location.x - Self.leading) / scale, in: vm) }.onEnded { _ in session.endScrub() })
        .help("点一下或拖动，看那一刻按着哪些键")
        .accessibilityHidden(true)
    }

    // MARK: - Bars

    private static func span(_ press: S99MacroTimeline.Press, _ clock: S99MacroClock, _ scale: Double) -> (from: Double, to: Double, width: CGFloat) {
        let from = Double(clock.times[press.start]), to = Double(press.end.map { clock.times[$0] } ?? clock.total)
        return (from, to, max(5, (to - from) * scale))
    }

    /// Bars too narrow for their name have it beside them: on the right, or on the left if another bar follows too closely.
    private func captions(_ timeline: S99MacroTimeline, clock: S99MacroClock, scale: Double, end: CGFloat) -> [UUID: HorizontalEdge] {
        var captions: [UUID: HorizontalEdge] = [:]
        for lane in 0..<timeline.laneCount {
            let presses = timeline.presses.filter { $0.lane == lane }
            /// Up to where the lane is taken.
            var taken: CGFloat = 0
            for (i, press) in presses.enumerated() {
                let span = Self.span(press, clock, scale), left = Self.leading + span.from * scale, right = left + span.width
                let name = Self.name(press), short = name.symbol ?? name.text
                defer { taken = max(taken, right) }
                guard TimeBar.width(of: short) + (name.symbol == nil ? 6 : 0) > span.width else { continue }
                let needed = TimeBar.width(of: short) + 2 * TimeBar.captionGap
                let next = i + 1 < presses.count ? Self.leading + Double(clock.times[presses[i + 1].start]) * scale : end
                if next - right >= needed {
                    captions[press.id] = .trailing
                    taken = right + needed
                } else if left - taken >= needed {
                    captions[press.id] = .leading
                }
            }
        }
        return captions
    }

    private func bar(_ press: S99MacroTimeline.Press, clock: S99MacroClock, scale: Double, lane: CGFloat, caption: HorizontalEdge?) -> some View {
        let shift = Double(drag?.shift ?? 0)
        let (from, to, width) = Self.span(press, clock, scale)
        return TimeBar(
            name: Self.name(press), caption: caption, length: Int(to - from), start: Int(from), width: width, height: min(38, lane - 6), isOdd: press.lane % 2 == 1,
            isLit: session.playing.map(press.isDown) ?? false, isOpen: press.end == nil && !press.isMouse,
            dragging: drag.map { $0.event == press.id ? .press : $0.event == press.eventIDs.last && press.end != nil ? .release : nil } ?? nil,
            drag: { edge, distance in moveEnd(edge == .press ? press.id : press.eventIDs.last ?? press.id, by: distance, scale: scale) },
            endDrag: endDrag, remove: { remove(press.eventIDs) }
        )
        #if DEBUG
        .background(GeometryReader { bar in Color.clear.onChange(of: bar.frame(in: .global), initial: true) { ClickCheck.barFrames[press.id] = $1 } })
        #endif
        .offset(x: Self.leading + (from + shift) * scale, y: Self.rulerHeight + lane * CGFloat(press.lane) + (lane - min(38, lane - 6)) / 2)
        .animation(drag == nil && !reduceMotion ? .spring(duration: 0.28, bounce: 0.12) : nil, value: from)
    }

    private func moveEnd(_ event: UUID, by distance: CGFloat, scale: Double) {
        if drag == nil {
            session.stop()
            guard let position = macro.events.firstIndex(where: { $0.id == event }) else { return }
            session.beginChange(of: macro.id, in: vm)
            drag = Drag(event: event, events: macro.events, time: S99MacroClock(macro.events).times[position], scale: scale)
        }
        guard let start = drag, start.event == event else { return }
        // Where a millisecond is narrower than a point, in steps that can be aimed at.
        let step = max(1, (1 / start.scale).rounded(.up))
        let moved = S99MacroTimeline.moving(event, to: Int(((Double(start.time) + distance / start.scale) / step).rounded() * step), in: start.events)
        drag?.shift = moved.shift
        session.change(macro.id, in: vm) { $0.events = moved.events }
    }

    private func endDrag() {
        guard drag != nil else { return }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12)) { drag = nil }
        session.endChange(in: vm)
    }

    private func remove(_ ids: [UUID]) {
        session.stop()
        session.change(macro.id, in: vm) { $0.events.removeAll { ids.contains($0.id) } }
    }

    private static func name(_ press: S99MacroTimeline.Press) -> (symbol: String?, text: String) {
        if press.isMouse { return (nil, "鼠标") }
        if press.isReleaseOnly { return (nil, "松开 " + S99KeyCatalog.hidUsageName(press.hidKeyCode)) }
        switch press.hidKeyCode {
        case 224, 228: return ("⌃", "Control")
        case 225, 229: return ("⇧", "Shift")
        case 226, 230: return ("⌥", "Option")
        case 227, 231: return ("⌘", "Command")
        default:
            // Short signs for keys whose names are longer than most bars.
            let signs: [UInt8: String] = [40: "↩", 41: "⎋", 42: "⌫", 43: "⇥", 44: "␣", 57: "⇪", 76: "⌦"]
            return (signs[press.hidKeyCode], S99KeyCatalog.hidUsageName(press.hidKeyCode))
        }
    }
}

/// One key from press to release, with handles at both ends.
private struct TimeBar: View {
    enum Edge { case press, release }

    let name: (symbol: String?, text: String)
    /// The side the name stands on when it does not fit in.
    let caption: HorizontalEdge?
    /// Milliseconds.
    let length: Int
    let start: Int
    let width: CGFloat
    let height: CGFloat
    let isOdd: Bool
    let isLit: Bool
    /// Never let go of.
    let isOpen: Bool
    let dragging: Edge?
    let drag: (Edge, CGFloat) -> Void
    let endDrag: () -> Void
    let remove: () -> Void
    @State private var isHovered = false

    static let captionGap: CGFloat = 5
    static func width(of name: String) -> CGFloat {
        ceil((name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)]).width)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(8, width / 2.5), style: .continuous)
        label
            .font(.body.weight(.medium))
            .foregroundStyle(isLit ? Theme.onIce : Color.primary)
            .lineLimit(1)
            .frame(width: width, height: height)
            .background(isLit ? AnyShapeStyle(Theme.ice) : AnyShapeStyle(isOdd ? Theme.barOdd : Theme.bar), in: shape)
            .overlay(shape.fill(Color.white.opacity(!isLit && (isHovered || dragging != nil) ? 0.10 : 0)))
            .overlay(shape.strokeBorder(Theme.accent.opacity(isLit || dragging != nil ? 0.95 : 0.38)))
            .overlay(alignment: caption == .leading ? .leading : .trailing) {
                if let caption {
                    let text = name.symbol ?? name.text, away = Self.width(of: text) + Self.captionGap
                    Text(text)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isLit ? Theme.accent : Color.primary)
                        .fixedSize()
                        .frame(width: Self.width(of: text), alignment: caption == .leading ? .trailing : .leading)
                        .offset(x: caption == .leading ? -away : away)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .leading) { handle(.press) }
            .overlay(alignment: .trailing) { if !isOpen { handle(.release) } }
            .overlay(alignment: dragging == .press ? .topLeading : .topTrailing) {
                if let dragging {
                    Text("\(dragging == .press ? start : start + length) ms，按住 \(length) ms")
                        .font(.caption.weight(.medium)).monospacedDigit()
                        .foregroundStyle(Theme.onIce)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.ice, in: Capsule())
                        .fixedSize()
                        .offset(y: height + 5)
                }
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .contextMenu { Button("删除这个键", role: .destructive, action: remove) }
            .help("\(name.text)：第 \(start) 毫秒按下，按住 \(length) 毫秒\(isOpen ? "，之后没有松开" : "")。拖两端微调，右键可删除")
            .zIndex(dragging == nil ? 0 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name.text)
            .accessibilityValue("第 \(start) 毫秒按下，按住 \(length) 毫秒")
    }

    @ViewBuilder
    private var label: some View {
        if let symbol = name.symbol {
            ViewThatFits(in: .horizontal) {
                Text("\(symbol) \(name.text)").padding(.horizontal, 10).fixedSize()
                Text(symbol).fixedSize()
                Color.clear.frame(width: 1, height: 1)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                Text(name.text).padding(.horizontal, 3).fixedSize()
                Color.clear.frame(width: 1, height: 1)
            }
        }
    }

    /// Reaches a little beyond narrow bars, so that both ends can always be got hold of.
    private func handle(_ edge: Edge) -> some View {
        let inside = min(9, width / 2)
        return Capsule()
            .fill(Color.white.opacity(isHovered || dragging == edge ? 0.75 : 0))
            .frame(width: 2.5, height: height * 0.42)
            .padding(edge == .press ? .leading : .trailing, 4)
            .frame(width: inside + 5, height: height, alignment: edge == .press ? .leading : .trailing)
            .contentShape(Rectangle())
            .columnResizePointer()
            .highPriorityGesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag(edge, $0.translation.width) }
                    .onEnded { _ in endDrag() }
            )
            .offset(x: edge == .press ? -5 : 5)
    }
}

/// Where the preview is. It moves on its own, so the bars are not drawn again for every frame.
private struct PlayLine: View {
    @ObservedObject var session: MacroSession
    let scale: Double
    let leading: CGFloat
    let top: CGFloat
    static let anchor = "play line"

    var body: some View {
        TimelineView(.animation(paused: session.run == nil)) { timeline in
            let time = session.run.map { $0.from + max(0, timeline.date.timeIntervalSince($0.start)) * 1000 / $0.slowness } ?? session.cursor
            HStack(spacing: 0) {
                Color.clear.frame(width: max(0, leading + time * scale - 6), height: 1)
                ZStack(alignment: .top) {
                    Rectangle().fill(Theme.playLine).frame(width: 2).shadow(color: Theme.iceDeep.opacity(0.6), radius: 3)
                    Triangle().fill(Theme.playLine).frame(width: 13, height: 9)
                }
                .frame(width: 13)
                .padding(.top, top - 20)
                .id(Self.anchor)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Triangle: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}
