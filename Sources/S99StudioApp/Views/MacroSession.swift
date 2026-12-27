import SwiftUI
import AppKit
import S99Core

/// What is going on with macros right now. The panel and the keyboard picture above it share this.
@MainActor
final class MacroSession: ObservableObject {
    static let maximumEvents = S99Protocol.maximumMacroEvents

    @Published var selectedID: UUID?
    @Published var usesFixedDelay = false
    @Published var fixedDelay = 25
    @Published private(set) var isRecording = false
    /// The next key clicked or pressed will play the macro.
    @Published private(set) var isChoosingTrigger = false
    /// How a key plays the macro, until one has been chosen.
    @Published var plannedMode = S99MacroTriggerMode.repeatCount
    @Published var plannedRepeats = 1
    /// The event the preview has reached.
    @Published private(set) var playing: Int?
    /// Keys to light up on the picture.
    @Published private(set) var held: Set<Int> = []

    /// Where the play line stands in the time view, in milliseconds.
    @Published private(set) var cursor = 0.0
    /// The play line on the move: from where, since when, and how much slower than the keyboard plays it.
    struct Run: Equatable { let from: Double, start: Date, slowness: Double }
    @Published private(set) var run: Run?

    /// The steps of each macro before its latest changes, and those taken back.
    @Published private var past: [UUID: [[S99MacroEvent]]] = [:]
    @Published private var future: [UUID: [[S99MacroEvent]]] = [:]
    /// Several changes that count as one: a drag, or everything recorded in one go.
    private var open: (id: UUID, before: [S99MacroEvent])?
    private weak var recorder: AppViewModel?

    /// Listens to the keyboard while a macro is recorded or its key is chosen.
    private var listener: Any?
    /// When the last recorded event happened.
    private var lastEvent: TimeInterval?
    /// Keys pressed while recording and not let go of yet, oldest first.
    private var down: [Down] = []
    private struct Down {
        let usage: UInt8
        let isWithCommand: Bool
        /// Command's release, if that came first.
        var commandReleased: UUID?
    }
    private var playback: Task<Void, Never>?

    /// The macro on screen. Always looked up afresh: a position kept from before a deletion points at nothing.
    func macro(in vm: AppViewModel) -> S99MacroDefinition? {
        vm.persisted.macros.first { $0.id == selectedID } ?? vm.persisted.macros.first
    }

    // MARK: - Macros

    /// Changes a macro and saves it; does nothing when it is gone.
    func change(_ id: UUID, in vm: AppViewModel, _ body: (inout S99MacroDefinition) -> Void) {
        guard let i = vm.persisted.macros.firstIndex(where: { $0.id == id }) else { return }
        let before = vm.persisted.macros[i].events
        body(&vm.persisted.macros[i])
        if open?.id != id, vm.persisted.macros[i].events != before { remember(before, of: id) }
        vm.savePersisted()
    }

    // MARK: - Undo

    private func remember(_ events: [S99MacroEvent], of id: UUID) {
        past[id, default: []].append(events)
        if past[id]!.count > 100 { past[id]!.removeFirst() }
        future[id] = nil
    }

    /// Everything until `endChange` is undone together.
    func beginChange(of id: UUID, in vm: AppViewModel) {
        guard open == nil, let macro = vm.persisted.macros.first(where: { $0.id == id }) else { return }
        open = (id, macro.events)
    }

    func endChange(in vm: AppViewModel) {
        guard let change = open else { return }
        open = nil
        if let now = vm.persisted.macros.first(where: { $0.id == change.id })?.events, now != change.before { remember(change.before, of: change.id) }
    }

    func canUndo(_ id: UUID?) -> Bool { id.map { past[$0]?.isEmpty == false } ?? false }
    func canRedo(_ id: UUID?) -> Bool { id.map { future[$0]?.isEmpty == false } ?? false }

    func undo(in vm: AppViewModel) { step(in: vm, from: \.past, to: \.future) }
    func redo(in vm: AppViewModel) { step(in: vm, from: \.future, to: \.past) }

    private func step(
        in vm: AppViewModel, from: ReferenceWritableKeyPath<MacroSession, [UUID: [[S99MacroEvent]]]>, to: ReferenceWritableKeyPath<MacroSession, [UUID: [[S99MacroEvent]]]>
    ) {
        stop()
        guard let id = macro(in: vm)?.id, let i = vm.persisted.macros.firstIndex(where: { $0.id == id }), let events = self[keyPath: from][id]?.popLast() else { return }
        self[keyPath: to][id, default: []].append(vm.persisted.macros[i].events)
        vm.persisted.macros[i].events = events
        cursor = min(cursor, Double(S99MacroClock(events).total))
        vm.savePersisted()
    }

    @discardableResult
    func addMacro(to vm: AppViewModel) -> S99MacroDefinition {
        stop()
        if vm.persisted.macros.count >= S99Protocol.maximumMacros, let last = vm.persisted.macros.last {
            vm.showToast("最多 \(S99Protocol.maximumMacros) 个宏")
            return last
        }
        // The lowest number not used yet, so that deleting one does not lead to two with the same name.
        let names = Set(vm.persisted.macros.map(\.name))
        let number = (1...).first { !names.contains("宏 \($0)") } ?? 1
        let macro = S99MacroDefinition(name: "宏 \(number)")
        vm.persisted.macros.append(macro)
        selectedID = macro.id
        vm.savePersisted()
        return macro
    }

    func delete(_ id: UUID, from vm: AppViewModel) {
        stop()
        guard let i = vm.persisted.macros.firstIndex(where: { $0.id == id }) else { return }
        vm.removeMacro(at: i)
        past[id] = nil
        future[id] = nil
        selectedID = (vm.persisted.macros.dropFirst(i).first ?? vm.persisted.macros.last)?.id
    }

    // MARK: - The key that plays it

    func chooseTrigger(in vm: AppViewModel) {
        let wasChoosing = isChoosingTrigger
        stop()
        guard !wasChoosing else { return }
        Self.releaseTextFocus()
        isChoosingTrigger = true
        // Set up here and now, not when the picture has caught up, or a quick press would be missed.
        listener = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self, weak vm] event in
            guard let self, let vm, let key = S99LayoutData.keyIndex(forCGKeyCode: event.keyCode, macMode: vm.deviceState.performance.osModeIsMac)
            else { return event }
            let isDown = event.type == .keyDown ? !event.isARepeat : event.keyCode == 57 || KeyPressMonitor.isModifierDown(event)
            if isDown {
                setTrigger(key, in: vm)
                flash(key)
            }
            return nil
        }
    }

    /// The key that played it already is given back.
    func setTrigger(_ key: Int, in vm: AppViewModel) {
        stop()
        guard key != Self.fnKey else {
            vm.showToast("Fn 不能用来播放宏")
            return
        }
        guard let macro = macro(in: vm), let position = vm.persisted.macros.firstIndex(where: { $0.id == macro.id }) else { return }
        let current = vm.triggers(ofMacroAt: position).first { $0.layer == .normal }
        let trigger = current?.value.macroTrigger
        vm.setTrigger(
            ofMacroAt: position, key: current?.key == key ? nil : key,
            mode: trigger?.mode ?? plannedMode, repeatCount: trigger?.repeatCount ?? plannedRepeats
        )
    }

    private static let fnKey = 90

    /// A name being edited would keep the keys to itself.
    private static func releaseTextFocus() {
        for window in NSApp.windows where window.firstResponder is NSTextView { window.makeFirstResponder(nil) }
    }

    /// A click on the keyboard picture puts one press of that key at the end.
    func add(key: Int, to vm: AppViewModel) {
        guard let usage = S99LayoutData.hidUsage(ofKey: key, macMode: vm.deviceState.performance.osModeIsMac) else {
            vm.showToast("Fn 只在键盘内部起作用，放不进宏")
            return
        }
        stopPlayback()
        let macro = macro(in: vm) ?? addMacro(to: vm)
        guard macro.events.count + 2 <= Self.maximumEvents else {
            vm.showToast("一个宏最多 \(Self.maximumEvents) 步")
            return
        }
        beginChange(of: macro.id, in: vm)
        for isDown in [true, false] { append(usage, isDown: isDown, delay: fixedDelay, to: macro.id, in: vm) }
        endChange(in: vm)
        flash(key)
    }

    private func append(_ usage: UInt8, isDown: Bool, delay: Int, to id: UUID, in vm: AppViewModel) {
        change(id, in: vm) { macro in
            guard macro.events.count < Self.maximumEvents else { return }
            macro.events.append(S99MacroEvent(
                isKeyDown: isDown, hidKeyCode: usage, keyLabel: S99KeyCatalog.hidUsageName(usage), delayMs: UInt16(delay)
            ))
        }
    }

    // MARK: - Recording

    func record(into vm: AppViewModel) {
        stop()
        let id = (macro(in: vm) ?? addMacro(to: vm)).id
        Self.releaseTextFocus()
        beginChange(of: id, in: vm)
        down = []
        recorder = vm
        isRecording = true
        listener = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self, weak vm] event in
            guard let self, let vm else { return event }
            return receive(event, into: id, of: vm) ? nil : event
        }
    }

    /// - Returns: whether the key belongs to the recording
    @discardableResult
    func receive(_ event: NSEvent, into id: UUID, of vm: AppViewModel) -> Bool {
        guard isRecording, let usage = S99KeyCatalog.cgKeyCodeToHID[event.keyCode] else { return false }
        if event.type != .flagsChanged && event.isARepeat { return true }
        let key = S99LayoutData.keyIndex(forHID: usage, macMode: vm.deviceState.performance.osModeIsMac)

        if event.type == .flagsChanged, event.keyCode == 57 { // Caps Lock reports its state, not the press
            guard hasRoomForAKey(in: id, of: vm) else { return true }
            note(usage, isDown: true, at: event.timestamp, in: id, of: vm)
            note(usage, isDown: false, at: nil, in: id, of: vm)
            if let key { flash(key) }
        } else if event.type == .flagsChanged ? KeyPressMonitor.isModifierDown(event) : event.type == .keyDown {
            // Still down as far as anybody knows: its release never got here.
            if down.contains(where: { $0.usage == usage }) { letGo(of: usage, in: id, of: vm) }
            guard hasRoomForAKey(in: id, of: vm) else { return true }
            note(usage, isDown: true, at: event.timestamp, in: id, of: vm)
            down.append(Down(usage: usage, isWithCommand: event.type == .keyDown && event.modifierFlags.contains(.command)))
            if let key { held.insert(key) }
        } else if let place = down.firstIndex(where: { $0.usage == usage }) {
            down.remove(at: place)
            let release = note(usage, isDown: false, at: event.timestamp, in: id, of: vm)
            if [227, 231].contains(usage) {
                for i in down.indices where down[i].isWithCommand && down[i].commandReleased == nil { down[i].commandReleased = release }
            }
            if let key { held.remove(key) }
        } // Otherwise it was pressed before the recording began, like the Return that started it.
        if isRecording, down.isEmpty, !hasRoomForAKey(in: id, of: vm, stops: false) { stop() }
        return true
    }

    /// For its press and its release, and for the releases still to come. Ends the recording if there is none.
    private func hasRoomForAKey(in id: UUID, of vm: AppViewModel, stops: Bool = true) -> Bool {
        guard let macro = vm.persisted.macros.first(where: { $0.id == id }) else { return false }
        if macro.events.count + down.count + 2 <= Self.maximumEvents { return true }
        if stops {
            stop()
            vm.showToast("一个宏最多 \(Self.maximumEvents) 步，录制已停止")
        }
        return false
    }

    /// - Parameter time: when it happened, which is how long the previous event has to wait; nil for right after it
    /// - Returns: the new event
    @discardableResult
    private func note(_ usage: UInt8, isDown: Bool, at time: TimeInterval?, in id: UUID, of vm: AppViewModel) -> UUID? {
        if let time {
            if !usesFixedDelay, let lastEvent {
                change(id, in: vm) { macro in
                    if let last = macro.events.indices.last { macro.events[last].delayMs = UInt16(min(60_000, max(1, ((time - lastEvent) * 1000).rounded()))) }
                }
            }
            lastEvent = time
        }
        append(usage, isDown: isDown, delay: usesFixedDelay ? fixedDelay : 15, to: id, in: vm)
        return vm.persisted.macros.first { $0.id == id }?.events.last?.id
    }

    /// Adds a release that never got here, because another app was in front by then for instance.
    private func letGo(of usage: UInt8, in id: UUID, of vm: AppViewModel) {
        guard let place = down.firstIndex(where: { $0.usage == usage }) else { return }
        let key = down.remove(at: place)
        change(id, in: vm) { macro in
            let release = S99MacroEvent(isKeyDown: false, hidKeyCode: usage, keyLabel: S99KeyCatalog.hidUsageName(usage), delayMs: UInt16(usesFixedDelay ? fixedDelay : 15))
            // With Command, the key was let go of first; otherwise its release would have come.
            if let command = key.commandReleased.flatMap({ id in macro.events.firstIndex { $0.id == id } }), command > 0 {
                macro.events.insert(release, at: command)
                if !usesFixedDelay {
                    let pause = macro.events[command - 1].delayMs, rest = min(10, pause / 2)
                    macro.events[command - 1].delayMs = pause - rest
                    macro.events[command].delayMs = rest
                }
            } else {
                macro.events.append(release)
            }
        }
    }

    // MARK: - Preview

    /// The keys down at one moment, as they lie on the picture.
    private func keysDown(at time: Double, in events: [S99MacroEvent], macMode: Bool) -> Set<Int> {
        guard let position = S99MacroClock(events).position(at: time) else { return [] }
        return Set(S99MacroTimeline(events).presses.filter { !$0.isMouse && $0.isDown(after: position) }.compactMap { S99LayoutData.keyIndex(forHID: $0.hidKeyCode, macMode: macMode) })
    }

    /// Puts the play line somewhere and lights the keys held there.
    func scrub(to time: Double, in vm: AppViewModel) {
        stopPlayback()
        guard let events = macro(in: vm)?.events else { return }
        cursor = min(max(0, time), Double(S99MacroClock(events).total))
        held = keysDown(at: cursor, in: events, macMode: vm.deviceState.performance.osModeIsMac)
    }

    func endScrub() { if run == nil, !held.isEmpty { held = [] } }

    /// Runs the play line over the macro. What takes the keyboard a blink is slowed down enough to follow.
    func playInTime(_ vm: AppViewModel) {
        stop()
        guard let events = macro(in: vm)?.events, !events.isEmpty else { return }
        let clock = S99MacroClock(events), macMode = vm.deviceState.performance.osModeIsMac
        let end = Double(max(clock.total, (clock.times.last ?? 0) + 1)), back = cursor
        let from = cursor < Double(clock.times.last ?? 0) ? cursor : 0
        let run = Run(from: from, start: Date(), slowness: max(1, 2600 / end))
        self.run = run
        playback = Task { [weak self] in
            for (position, time) in clock.times.enumerated() where Double(time) >= from || clock.times.dropFirst(position + 1).allSatisfy({ Double($0) > from }) {
                let wait = (Double(time) - from) * run.slowness / 1000 - Date().timeIntervalSince(run.start)
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                guard let self, !Task.isCancelled else { return }
                playing = position
                held = keysDown(at: Double(time), in: events, macMode: macMode)
            }
            let rest = (end - from) * run.slowness / 1000 - Date().timeIntervalSince(run.start)
            if rest > 0 { try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000)) }
            guard let self, !Task.isCancelled else { return }
            stopPlayback()
            cursor = back < Double(clock.times.last ?? 0) ? back : 0
        }
    }

    /// Lights the keys in order, slowly enough to follow. Nothing is typed.
    func play(_ vm: AppViewModel) {
        stop()
        guard let events = macro(in: vm)?.events else { return }
        let macMode = vm.deviceState.performance.osModeIsMac
        playback = Task { [weak self] in
            for (position, event) in events.enumerated() {
                guard let self, !Task.isCancelled else { return }
                playing = position
                if !event.isMouse, let key = S99LayoutData.keyIndex(forHID: event.hidKeyCode, macMode: macMode) {
                    if event.isKeyDown { held.insert(key) } else { held.remove(key) }
                }
                try? await Task.sleep(nanoseconds: UInt64(min(900, max(220, Int(event.delayMs)))) * 1_000_000)
            }
            guard !Task.isCancelled else { return }
            self?.stopPlayback()
        }
    }

    func stop() {
        if let listener { NSEvent.removeMonitor(listener) }
        listener = nil
        lastEvent = nil
        if isRecording {
            isRecording = false
            if let recorder {
                // Nothing may stay down when the macro is over.
                if let id = open?.id { for key in down.reversed() { letGo(of: key.usage, in: id, of: recorder) } }
                endChange(in: recorder)
            }
            down = []
        }
        if isChoosingTrigger { isChoosingTrigger = false }
        stopPlayback()
    }

    private func stopPlayback() {
        playback?.cancel()
        playback = nil
        if let run {
            // Stays where it was stopped.
            cursor = run.from + Date().timeIntervalSince(run.start) * 1000 / run.slowness
            self.run = nil
        }
        if playing != nil { playing = nil }
        if !held.isEmpty { held = [] }
    }

    private func flash(_ key: Int) {
        held.insert(key)
        Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            held.remove(key)
        }
    }
}
