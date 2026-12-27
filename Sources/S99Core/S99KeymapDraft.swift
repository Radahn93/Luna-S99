import Foundation

/// Key changes the user has made but not yet written to the keyboard.
///
/// Edits are kept apart from what was read from the hardware. Writing merges them into a matrix that
/// has just been read (see `S99KeyWrite`), so a change to one key can never overwrite the others with defaults.
public struct S99KeymapDraft: Codable, Equatable, Sendable {
    public struct Change: Codable, Equatable, Sendable {
        public let layer: S99KeyLayer
        public let index: Int
        public let before: S99KeyTuple?
        public let after: S99KeyTuple?
    }

    private var normal: [Int: S99KeyTuple] = [:]
    private var fn: [Int: S99KeyTuple] = [:]
    private var history: [[Change]] = []

    public init() {}

    public var count: Int { normal.count + fn.count }
    public var isEmpty: Bool { normal.isEmpty && fn.isEmpty }
    public var canUndo: Bool { !history.isEmpty }

    public func edits(on layer: S99KeyLayer) -> [Int: S99KeyTuple] {
        layer == .normal ? normal : fn
    }

    public subscript(layer: S99KeyLayer, index: Int) -> S99KeyTuple? {
        edits(on: layer)[index]
    }

    /// Records one or more edits as a single undo step. An edit equal to what the keyboard already
    /// holds removes the pending change instead of queueing a pointless write.
    public mutating func stage(
        _ values: [Int: S99KeyTuple],
        on layer: S99KeyLayer,
        hardware: [Int: S99KeyTuple]
    ) {
        var step: [Change] = []
        for (index, value) in values.sorted(by: { $0.key < $1.key }) {
            let before = self[layer, index]
            let after: S99KeyTuple? = hardware[index] == value ? nil : value
            guard before != after else { continue }
            set(after, layer: layer, index: index)
            step.append(Change(layer: layer, index: index, before: before, after: after))
        }
        if !step.isEmpty { history.append(step) }
    }

    /// Reverts the latest step and returns the keys it touched.
    @discardableResult
    public mutating func undo() -> [Change] {
        guard let step = history.popLast() else { return [] }
        for change in step.reversed() { set(change.before, layer: change.layer, index: change.index) }
        return step
    }

    public mutating func discard() {
        self = S99KeymapDraft()
    }

    /// Takes back the change to one key, whatever the keyboard holds there.
    public mutating func withdraw(_ layer: S99KeyLayer, _ index: Int) {
        guard let before = self[layer, index] else { return }
        set(nil, layer: layer, index: index)
        history.append([Change(layer: layer, index: index, before: before, after: nil)])
    }

    /// Settles what has been written, as it was when the writing began. A key changed again since then keeps its newer
    /// change, and one whose change was taken back gets the old value to write.
    /// - Parameters:
    ///   - written: the edits that were sent
    ///   - stored: what the keyboard holds now
    ///   - before: what it held until then
    public mutating func settle(_ layer: S99KeyLayer, written: [Int: S99KeyTuple], stored: [Int: S99KeyTuple], before: [Int: S99KeyTuple]) {
        for (index, value) in written where stored[index] == value {
            let now = self[layer, index]
            if now == value {
                set(nil, layer: layer, index: index)
            } else if now == nil, let old = before[index], old != value {
                set(old, layer: layer, index: index)
            }
            // Undoing leads back to what the keyboard holds, not to a time before it was written. In the steps taken since,
            // "no change" stood for the old value and now stands for the new one.
            func seenFromNow(_ state: S99KeyTuple?) -> S99KeyTuple? { state == value ? nil : state ?? before[index] }
            var isNewer = true
            for step in history.indices.reversed() {
                for position in history[step].indices.reversed() where history[step][position].layer == layer && history[step][position].index == index {
                    let change = history[step][position]
                    if change.after == value { isNewer = false }
                    if isNewer {
                        history[step][position] = Change(layer: layer, index: index, before: seenFromNow(change.before), after: seenFromNow(change.after))
                    } else {
                        history[step].remove(at: position)
                    }
                }
            }
            history.removeAll(where: \.isEmpty)
        }
    }

    /// Drops edits the keyboard holds already.
    public mutating func prune(_ layer: S99KeyLayer, stored: [Int: S99KeyTuple]) {
        let done = edits(on: layer).filter { stored[$0.key] == $0.value }.keys
        for index in done { forget(layer, index) }
    }

    /// Drops one edit and the steps that led to it.
    private mutating func forget(_ layer: S99KeyLayer, _ index: Int) {
        set(nil, layer: layer, index: index)
        history = history.map { $0.filter { $0.layer != layer || $0.index != index } }.filter { !$0.isEmpty }
    }

    /// The list of macros has changed, so going back to an earlier trigger would play another macro. The edits stay;
    /// only the way back is gone.
    public mutating func forgetStepsWithMacros(and touched: [S99KeyLayer: Set<Int>]) {
        history = history.map { step in
            step.filter { change in
                !(change.before?.isMacro ?? false) && !(change.after?.isMacro ?? false) && touched[change.layer]?.contains(change.index) != true
            }
        }.filter { !$0.isEmpty }
    }

    private mutating func set(_ value: S99KeyTuple?, layer: S99KeyLayer, index: Int) {
        if layer == .normal { normal[index] = value } else { fn[index] = value }
    }
}
