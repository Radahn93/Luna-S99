import SwiftUI
import S99Core

/// Below the keyboard on the macro page: which macro, what it does along a time line, and the controls of
/// a tape recorder.
struct MacroEditorView: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var session: MacroSession
    @State private var asksToDelete = false
    @State private var asksToWrite = false
    /// What the question is about. Written exactly as shown, whatever happens meanwhile.
    @State private var plan: MacroWritePlan?
    @State private var problems: [String] = []
    @State private var asksForName = false
    @State private var newName = ""
    @State private var zoom = 1.0

    private var macro: S99MacroDefinition? { session.macro(in: vm) }
    private var showsSteps: Bool { vm.persisted.macroShowsSteps ?? false }

    var body: some View {
        VStack(spacing: 0) {
            header
            // Also for a macro that has just been emptied, or there would be no way back.
            if let macro, !macro.events.isEmpty || session.canUndo(macro.id) || session.canRedo(macro.id), !session.isChoosingTrigger { tools(macro).padding(.top, 8) }
            Group {
                if session.isChoosingTrigger {
                    hint("scope", "选一个键来播放这个宏", "点图上的键帽，或直接按键盘上的键。它原来的功能会被替换")
                } else if let macro, !macro.events.isEmpty {
                    if showsSteps {
                        MacroTimelineView(session: session, macro: macro, macMode: vm.deviceState.performance.osModeIsMac) { change in
                            session.change(macro.id, in: vm, change)
                        }
                    } else {
                        MacroTimeView(vm: vm, session: session, macro: macro, zoom: zoom)
                    }
                } else if session.isRecording {
                    hint("waveform", "正在录制", "依次按下要记录的键", tint: .red)
                } else {
                    hint("hand.tap", "按一个键，打出一串键", "点「录制」后按键，或直接点图上的键帽")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 6)
            controls
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .mainPanel()
        .onDisappear { session.stop() }
        .onChange(of: macro?.id) { _, _ in zoom = 1 }
    }

    // MARK: - Which macro

    private var header: some View {
        VStack(alignment: .trailing, spacing: 5) {
            HStack(spacing: 8) {
                if let macro { chooser(macro) }
                Button("新建宏", systemImage: "plus") { session.addMacro(to: vm) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(QuietButtonStyle())
                    .help("新建宏")
                Spacer(minLength: 10)
                if let macro, let position = vm.persisted.macros.firstIndex(where: { $0.id == macro.id }) { trigger(position) }
                Button(vm.isBusy ? "正在写入…" : "写入键盘") { askToWrite() }
                    .glassButton(prominent: true)
                    .disabled(vm.isBusy || vm.persisted.macros.isEmpty && !vm.hasPendingTriggers)
            }
            if !vm.persisted.macros.isEmpty {
                HStack(spacing: 16) {
                    if let macro, !macro.events.isEmpty { reading(macro) }
                    Spacer(minLength: 0)
                    Label("将覆盖键盘中的全部宏", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(Theme.warning)
                        .fixedSize()
                        .help("键盘里原有的宏会全部换成这里的")
                }
            }
        }
        .confirmationDialog("写入键盘？", isPresented: $asksToWrite, presenting: plan) { plan in
            Button("写入") { Task { await vm.writeMacros(plan) } }
            Button("取消", role: .cancel) {}
        } message: { plan in
            Text(plan.summary)
        }
        .alert("这些宏还不能写入", isPresented: Binding(get: { !problems.isEmpty }, set: { if !$0 { problems = [] } })) {
            Button("好") {}
        } message: {
            Text(problems.prefix(6).joined(separator: "\n") + (problems.count > 6 ? "\n还有 \(problems.count - 6) 处" : ""))
        }
        .alert("给宏改名", isPresented: $asksForName) {
            TextField("名称", text: $newName)
            Button("好") { if let macro { session.change(macro.id, in: vm) { $0.name = newName } } }
            Button("取消", role: .cancel) {}
        }
    }

    /// Says in one line what the macro types. The bars below say when.
    private func reading(_ macro: S99MacroDefinition) -> some View {
        let text = S99MacroReading.text(macro.events)
        return HStack(spacing: 8) {
            Text("打出").foregroundStyle(.secondary)
            Text(text).fontWeight(.semibold).lineLimit(1).truncationMode(.tail)
        }
        .font(.body)
        .padding(.leading, 13)
        .help(text)
        .accessibilityElement(children: .combine)
    }

    private func askToWrite() {
        session.stop()
        // Without the keyboard nothing is overwritten; the macros are only kept on this Mac. That, or that the keys have to be
        // read first, is then all there is to say.
        guard vm.isReachable, vm.knowsTriggers else { Task { await vm.writeMacros() }; return }
        problems = vm.macroProblems
        guard problems.isEmpty else { return }
        plan = MacroWritePlan(vm: vm)
        asksToWrite = true
    }

    private func chooser(_ macro: S99MacroDefinition) -> some View {
        Menu {
            Picker("宏", selection: Binding(get: { macro.id }, set: { session.stop(); session.selectedID = $0 })) {
                ForEach(vm.persisted.macros) { macro in
                    let name = macro.name.isEmpty ? "未命名" : macro.name, text = S99MacroReading.text(macro.events)
                    Text(text.isEmpty ? name : "\(name)：\(text.count > 24 ? text.prefix(24) + "…" : text)").tag(macro.id)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("改名…") { newName = macro.name; asksForName = true }
        } label: {
            MenuFace(title: macro.name.isEmpty ? "未命名" : macro.name).fontWeight(.semibold)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(session.isRecording || session.isChoosingTrigger)
        .help("切换或改名")
    }

    // MARK: - How it is shown

    private func tools(_ macro: S99MacroDefinition) -> some View {
        let total = S99MacroClock(macro.events).total
        return HStack(spacing: 4) {
            Button("撤销", systemImage: "arrow.uturn.backward") { session.undo(in: vm) }
                .disabled(!session.canUndo(macro.id) || session.isRecording)
                .keyboardShortcut("z")
                .help("撤销 ⌘Z")
            Button("重做", systemImage: "arrow.uturn.forward") { session.redo(in: vm) }
                .disabled(!session.canRedo(macro.id) || session.isRecording)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .help("重做 ⇧⌘Z")
            if macro.events.isEmpty { Spacer(minLength: 0) } else { viewTools(total) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(QuietButtonStyle())
        .font(.body)
        .frame(height: 34)
    }

    private func viewTools(_ total: Int) -> some View {
        Group {
            Hairline(isVertical: true).frame(height: 18).padding(.horizontal, 8)
            PillPicker(options: [(true, "步骤"), (false, "时间")], selection: Binding(get: { showsSteps }, set: { session.stop(); vm.persisted.macroShowsSteps = $0; vm.savePersisted() }), isTinted: true)
                .accessibilityLabel("显示方式")
            Hairline(isVertical: true).frame(height: 18).padding(.horizontal, 8)
            Text("总时长 ").foregroundStyle(.secondary) + Text(Self.seconds(total)).monospacedDigit()
            if let run = session.run, run.slowness > 1.05 {
                Text("放慢 \(Int(run.slowness.rounded())) 倍播放").font(.caption).foregroundStyle(.secondary).padding(.leading, 6)
            }
            Spacer(minLength: 12)
            if !showsSteps {
                Button("缩小", systemImage: "minus.magnifyingglass") { setZoom(zoom / 1.5) }.disabled(zoom <= MacroTimeView.zooms.lowerBound)
                // Even steps feel even when each one multiplies.
                Slider(value: Binding(get: { log2(zoom) }, set: { zoom = pow(2, $0) }), in: log2(MacroTimeView.zooms.lowerBound)...log2(MacroTimeView.zooms.upperBound)) { Text("缩放") }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 170)
                    .help("缩放，双击回到刚好放下")
                    .simultaneousGesture(TapGesture(count: 2).onEnded { zoom = 1 })
                Button("放大", systemImage: "plus.magnifyingglass") { setZoom(zoom * 1.5) }.disabled(zoom >= MacroTimeView.zooms.upperBound)
            }
        }
    }

    private func setZoom(_ value: Double) { zoom = min(max(value, MacroTimeView.zooms.lowerBound), MacroTimeView.zooms.upperBound) }

    private static func seconds(_ milliseconds: Int) -> String {
        milliseconds < 100 ? "\(milliseconds) ms" : String(format: "%.2f s", Double(milliseconds) / 1000)
    }

    // MARK: - Which key plays it

    /// Reads as a sentence: press Insert, play 1 time.
    private func trigger(_ position: Int) -> some View {
        let found = vm.triggers(ofMacroAt: position), first = found.first
        let isPending = first.map { vm.draft[$0.layer, $0.key] != nil } ?? false
        let current = first?.value.macroTrigger, mode = current?.mode ?? session.plannedMode, repeats = current?.repeatCount ?? session.plannedRepeats
        return HStack(spacing: 4) {
            Text("按").foregroundStyle(.secondary)
            Button { session.chooseTrigger(in: vm) } label: {
                HStack(spacing: 5) {
                    if isPending { Circle().fill(Theme.gold).frame(width: 7, height: 7) }
                    if session.isChoosingTrigger {
                        Text("点一个键…")
                    } else if let first {
                        Text((first.layer == .fn ? "Fn + " : "") + (S99LayoutData.byIndex[first.key]?.name ?? "") + (found.count > 1 ? " 等 \(found.count) 个" : ""))
                    } else {
                        Text("选一个键")
                    }
                }
            }
            .buttonStyle(QuietButtonStyle(tint: session.isChoosingTrigger ? Theme.accent : nil, isActive: session.isChoosingTrigger))
            .help(isPending ? "还没写进键盘。点一下可以换一个键" : "点一下，再点图上的键")
            Text("播放").foregroundStyle(.secondary).padding(.trailing, 4)
            Menu {
                ForEach([1, 2, 3, 5, 10], id: \.self) { count in
                    Button("\(count) 次") { setTrigger(position, .repeatCount, count) }
                }
                Divider()
                Button("直到松开") { setTrigger(position, .holdLoop, 1) }
                Button("直到再按一次") { setTrigger(position, .toggleLoop, 1) }
                if let first, first.layer == .normal {
                    Divider()
                    Button("取消触发键") { vm.setTrigger(ofMacroAt: position, key: nil, mode: mode, repeatCount: repeats) }
                }
            } label: {
                MenuFace(title: mode == .repeatCount ? "\(repeats) 次" : mode == .holdLoop ? "直到松开" : "直到再按一次")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.trailing, 6)
        }
        .font(.body)
        .disabled(session.isRecording || vm.isBusy)
    }

    private func setTrigger(_ position: Int, _ mode: S99MacroTriggerMode, _ repeats: Int) {
        session.plannedMode = mode
        session.plannedRepeats = repeats
        for old in vm.triggers(ofMacroAt: position) {
            vm.stageKey(layer: old.layer, index: old.key, value: .macro(index: UInt8(clamping: position), mode: mode, repeatCount: UInt8(clamping: repeats)))
        }
    }

    private func hint(_ icon: String, _ title: String, _ detail: String, tint: Color = Theme.accent) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 26, weight: .light)).foregroundStyle(tint)
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }
    }

    // MARK: - Controls

    private var controls: some View {
        let macro = macro, events = macro?.events ?? []
        let isFull = events.count >= MacroSession.maximumEvents
        return ZStack {
            HStack(spacing: 8) {
                Button {
                    if session.playing != nil || session.run != nil { session.stop() } else if showsSteps { session.play(vm) } else { session.playInTime(vm) }
                } label: {
                    let isPlaying = session.playing != nil || session.run != nil
                    Label(isPlaying ? "停止" : "预览", systemImage: isPlaying ? "stop.fill" : "play.fill")
                }
                .disabled(events.isEmpty || session.isRecording)
                .help("在图上演示一遍，不会真的打字")
                Hairline(isVertical: true).frame(height: 18)
                Button {
                    session.isRecording ? session.stop() : session.record(into: vm)
                } label: {
                    HStack(spacing: 8) {
                        if session.isRecording { Image(systemName: "stop.fill").foregroundStyle(.red) } else { Circle().fill(.red).frame(width: 10, height: 10) }
                        Text(session.isRecording ? "停止录制" : "录制")
                    }
                }
                .disabled(isFull && !session.isRecording)
            }
            HStack(spacing: 10) {
                Toggle("固定间隔", isOn: $session.usesFixedDelay)
                    .toggleStyle(TrailingSwitch())
                    .help("录制时不管打字快慢，每步都停同样久")
                if session.usesFixedDelay {
                    Stepper("\(session.fixedDelay) 毫秒", value: $session.fixedDelay, in: 5...1000, step: 5).monospacedDigit()
                }
                Spacer()
                if let macro {
                    if !events.isEmpty { Text("\(events.count) / \(MacroSession.maximumEvents) 步").monospacedDigit().foregroundStyle(.secondary) }
                    Button("清空") { session.stop(); session.change(macro.id, in: vm) { $0.events = [] } }
                        .disabled(events.isEmpty)
                    Button("删除宏", systemImage: "trash", role: .destructive) { asksToDelete = true }
                        .labelStyle(.iconOnly)
                        .help("删除这个宏")
                }
            }
        }
        .font(.body)
        .buttonStyle(QuietButtonStyle())
        .frame(height: 32)
        .confirmationDialog("删除「\(macro?.name ?? "")」？", isPresented: $asksToDelete) {
            Button("删除", role: .destructive) { if let macro { session.delete(macro.id, from: vm) } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("键盘按顺序认宏，删掉后后面的宏会往前移。绑过的键会自动跟着改，下次在这一页写入时一起生效。")
        }
    }
}

/// The words first, then the switch.
private struct TrailingSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 9) {
            configuration.label
            Toggle(isOn: configuration.$isOn) { configuration.label }.labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

// MARK: - Step by step

/// Bars run from the press of a key to its release; the dots below are the steps, with the pause between
/// them.
private struct MacroTimelineView: View {
    @ObservedObject var session: MacroSession
    /// Handed over whole. Looking it up here would fail for the moment after it was deleted.
    let macro: S99MacroDefinition
    let macMode: Bool
    let change: ((inout S99MacroDefinition) -> Void) -> Void

    private static let rulerHeight: CGFloat = 44

    var body: some View {
        let events = macro.events, timeline = S99MacroTimeline(events)
        GeometryReader { geo in
            let marks = marks(events.count, timeline, fitting: geo.size.width - 24)
            let lane = min(timeline.laneCount == 1 ? 68 : 58, max(34, (geo.size.height - Self.rulerHeight - 12) / CGFloat(max(1, timeline.laneCount))))
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ZStack(alignment: .topLeading) {
                            ForEach(timeline.presses) { press in
                                let from = marks[press.start], to = marks[press.end ?? events.count]
                                PressBar(
                                    press: press, width: max(28, to - from), height: lane - 8, isLit: session.playing.map(press.isDown) ?? false,
                                    keycap: keycap(press), remove: { remove(press.eventIDs) }
                                )
                                .offset(x: from, y: lane * CGFloat(press.lane) + 4)
                                .transition(.scale(scale: 0.9).combined(with: .opacity))
                            }
                        }
                        .frame(width: marks.last, height: lane * CGFloat(timeline.laneCount), alignment: .topLeading)
                        ruler(events, marks: marks)
                    }
                    .animation(.spring(duration: 0.3, bounce: 0.2), value: timeline)
                    .padding(.horizontal, 12)
                    .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .mask {
                    // A soft edge says that there is more to scroll to.
                    let fade = marks.last! + 24 > geo.size.width + 1 ? 22 / geo.size.width : 0
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: fade / 2),
                        .init(color: .black, location: 1 - fade), .init(color: .clear, location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                }
                .onChange(of: events.count) { old, new in
                    if new > old, let last = events.last { withAnimation { proxy.scrollTo(last.id, anchor: .trailing) } }
                }
                .onChange(of: session.playing) { _, position in
                    if let position, events.indices.contains(position) { withAnimation { proxy.scrollTo(events[position].id) } }
                }
            }
        }
    }

    /// Where each step starts, and the end. Pauses in which no key is down need less room; a short macro
    /// spreads out to fill the panel.
    private func marks(_ count: Int, _ timeline: S99MacroTimeline, fitting width: CGFloat) -> [CGFloat] {
        let widths: [CGFloat] = (0..<count).map { position in timeline.presses.contains { $0.isDown(after: position) } ? 76 : 58 }
        let stretch = min(1.6, max(1, width / widths.reduce(0, +)))
        return widths.reduce(into: [0]) { $0.append($0.last! + $1 * stretch) }
    }

    private func ruler(_ events: [S99MacroEvent], marks: [CGFloat]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(events.enumerated()), id: \.element.id) { position, event in
                let isLast = position == events.count - 1
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(Color.primary.opacity(isLast ? 0.08 : 0.18))
                        .frame(height: 1.5)
                        .offset(y: 5.25)
                    Circle()
                        .fill(session.playing == position ? Theme.accent : Color.primary.opacity(event.isKeyDown ? 0.75 : 0.35))
                        .frame(width: 8, height: 8)
                        .offset(x: -4, y: 2)
                    DelayField(delay: event.delayMs) { delay in
                        change { macro in
                            if let i = macro.events.firstIndex(where: { $0.id == event.id }) { macro.events[i].delayMs = delay }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .offset(y: 15)
                    .help(isLast ? "最后停多久，循环播放时才用得上" : "这一步之后停多久")
                }
                .frame(width: marks[position + 1] - marks[position], height: Self.rulerHeight, alignment: .topLeading)
                .id(event.id)
            }
        }
    }

    private func keycap(_ press: S99MacroTimeline.Press) -> S99KeycapGeometry? {
        guard !press.isMouse else { return nil }
        return S99LayoutData.keyIndex(forHID: press.hidKeyCode, macMode: macMode).flatMap(S99ArtworkGeometry.keycap)
    }

    private func remove(_ ids: [UUID]) {
        session.stop()
        change { $0.events.removeAll { ids.contains($0.id) } }
    }
}

/// How long the macro waits after a step.
private struct DelayField: View {
    let delay: UInt16
    let set: (UInt16) -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 3) {
            TextField("毫秒", value: Binding(get: { Int(delay) }, set: { set(UInt16(min(60_000, max(0, $0)))) }), format: .number.grouping(.never))
                .textFieldStyle(.plain)
                .monospacedDigit()
                .fixedSize()
                .onSubmit { TextFocus.release() }
            Text("ms").foregroundStyle(.tertiary)
        }
        .font(.caption)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(isHovered ? 0.12 : 0.05), in: Capsule())
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("等待毫秒数")
    }
}

/// One key from press to release.
private struct PressBar: View {
    let press: S99MacroTimeline.Press
    let width: CGFloat
    let height: CGFloat
    let isLit: Bool
    let keycap: S99KeycapGeometry?
    let remove: () -> Void
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(14, height / 3), style: .continuous), image = height - 10
        // With room for only one of the two: letters have their keycap, but Space, Return or a key that sends
        // something else than it says needs its name.
        let isTight = width < image + 54, isPlain = keycap.map { $0.base.width < $0.base.height * 1.2 } ?? false && press.hidKeyCode < 224
        HStack(spacing: 7) {
            if let keycap, !isTight || isPlain {
                // Wide and tall keys show their middle, so all bars start alike.
                KeycapImage(cap: keycap, scale: image / min(keycap.base.width, keycap.base.height))
                    .frame(width: image, height: image)
                    .clipShape(RoundedRectangle(cornerRadius: min(9, height / 5), style: .continuous))
            }
            if !isTight || !isPlain { Text(name).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7) }
            if !isTight { Spacer(minLength: 0) }
        }
        .padding(5)
        .frame(width: width, height: height)
        .foregroundStyle(isLit ? Theme.onIce : Color.primary)
        .background(isLit ? AnyShapeStyle(Theme.ice) : AnyShapeStyle(Theme.accent.opacity(isHovered ? 0.26 : 0.16)), in: shape)
        .overlay(shape.strokeBorder(Theme.accent.opacity(isLit ? 0.9 : 0.35)))
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Button("删除这个键", systemImage: "xmark.circle.fill", action: remove)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color.white, Color.black.opacity(0.65))
                    .font(.system(size: 16))
                    .offset(x: 5, y: -5)
            }
        }
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .animation(.easeOut(duration: 0.1), value: isLit)
        .help(press.end == nil ? "\(name)：按下后没有松开" : name)
        .accessibilityElement(children: .combine)
    }

    private var name: String {
        if press.isMouse { return "鼠标" }
        let name = S99KeyCatalog.hidUsageName(press.hidKeyCode)
        if press.isReleaseOnly { return "松开 " + name }
        return name.hasPrefix("左 ") ? String(name.dropFirst(2)) : name
    }
}
