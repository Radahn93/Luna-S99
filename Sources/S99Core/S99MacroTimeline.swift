import Foundation

/// A macro as a player piano roll: every key is one bar from its press to its release, and keys held
/// together lie in separate lanes.
public struct S99MacroTimeline: Equatable, Sendable {
    public struct Press: Identifiable, Equatable, Sendable {
        /// The event that opened this bar.
        public let id: UUID
        public let hidKeyCode: UInt8
        public let isMouse: Bool
        /// Positions in the macro's list of events.
        public let start: Int
        /// Nil when the macro never lets go of the key.
        public fileprivate(set) var end: Int?
        public let lane: Int
        /// Everything that disappears when this bar is removed.
        public fileprivate(set) var eventIDs: [UUID]

        public func isDown(after event: Int) -> Bool { start <= event && event < (end ?? .max) }
        /// A release of a key that was not down. It does nothing.
        public var isReleaseOnly: Bool { end == start }
    }

    public let presses: [Press]
    public let laneCount: Int

    public init(_ events: [S99MacroEvent]) {
        var presses: [Press] = []
        /// The last event each lane is taken up to.
        var lanes: [Int] = []
        for (position, event) in events.enumerated() {
            if !event.isKeyDown, let open = presses.lastIndex(where: {
                $0.end == nil && $0.hidKeyCode == event.hidKeyCode && $0.isMouse == event.isMouse
            }) {
                presses[open].end = position
                presses[open].eventIDs.append(event.id)
                lanes[presses[open].lane] = position
                continue
            }
            let lane = lanes.firstIndex { $0 < position } ?? lanes.count
            // A release without a press takes one place of its own.
            let busyUntil = event.isKeyDown ? Int.max : position
            if lane == lanes.count { lanes.append(busyUntil) } else { lanes[lane] = busyUntil }
            presses.append(Press(
                id: event.id, hidKeyCode: event.hidKeyCode, isMouse: event.isMouse,
                start: position, end: event.isKeyDown ? nil : position, lane: lane, eventIDs: [event.id]
            ))
        }
        self.presses = presses
        laneCount = lanes.count
    }
}

/// When everything in a macro happens, in milliseconds from its start.
public struct S99MacroClock: Equatable, Sendable {
    /// Start of each event.
    public let times: [Int]
    /// Including the pause after the last event.
    public let total: Int

    public init(_ events: [S99MacroEvent]) {
        var now = 0
        times = events.map { event in
            defer { now += Int(event.delayMs) }
            return now
        }
        total = now
    }

    /// The last event that has happened by then.
    public func position(at time: Double) -> Int? { times.lastIndex { Double($0) <= time } }
}

extension S99MacroTimeline {
    /// Moves one end of a bar to another moment and leaves everything else where it is, also when the end passes
    /// other keys on its way. A key cannot be released before it is pressed, nor pressed again while it is down.
    /// - Returns: the new events, and how far the whole macro moved towards the start: it always begins with its first event
    public static func moving(_ id: UUID, to time: Int, in events: [S99MacroEvent]) -> (events: [S99MacroEvent], shift: Int) {
        guard let moved = events.firstIndex(where: { $0.id == id }), let last = events.last else { return (events, 0) }
        let times = S99MacroClock(events).times, presses = S99MacroTimeline(events).presses
        let same = events.indices.filter { $0 != moved && events[$0].hidKeyCode == events[moved].hidKeyCode && events[$0].isMouse == events[moved].isMouse }
        var earliest = 0, latest = Int.max
        if let before = same.last(where: { $0 < moved }) {
            // Its own press, which it has to outlast, or the release of an earlier one.
            earliest = times[before] + (presses.contains { $0.start == before && $0.end == moved } ? 1 : 0)
        }
        if let after = same.first(where: { $0 > moved }) {
            latest = times[after] - (presses.contains { $0.start == moved && $0.end == after } ? 1 : 0)
        }
        var line = events.indices.map { (event: events[$0], time: times[$0], order: $0) }
        line[moved].time = max(earliest, min(max(earliest, latest), time))
        line.sort { ($0.time, $0.order) < ($1.time, $1.order) }
        let start = line[0].time
        for i in line.indices {
            let pause = i + 1 < line.count ? line[i + 1].time - line[i].time : Int(last.delayMs)
            line[i].event.delayMs = UInt16(max(0, min(60_000, pause)))
        }
        return (line.map(\.event), start)
    }
}
