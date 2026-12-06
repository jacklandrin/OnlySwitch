import Foundation
import RemoteCore

/// An ordered queue of wire events that merges consecutive moves and in-flight scrolls.
struct RemoteTrackpadEventQueue: Equatable, Sendable {
    private(set) var events: [RemoteTrackpadEvent] = []

    var isEmpty: Bool { events.isEmpty }

    /// Appends, merging into the last event when both are `.move`, or both are `.scroll` with the same phase
    /// and that phase is `.changed` or `.momentum`.
    mutating func append(_ event: RemoteTrackpadEvent) {
        switch (events.last, event) {
        case let (.move(lastDX, lastDY)?, .move(dx, dy)):
            events[events.count - 1] = .move(dx: lastDX + dx, dy: lastDY + dy)
        case let (.scroll(lastDX, lastDY, lastPhase)?, .scroll(dx, dy, phase))
            where lastPhase == phase && (phase == .changed || phase == .momentum):
            events[events.count - 1] = .scroll(dx: lastDX + dx, dy: lastDY + dy, phase: phase)
        default:
            events.append(event)
        }
    }

    /// Removes and returns up to `RemoteTrackpadLimits.maximumEventsPerBatch` events.
    mutating func takeBatch() -> [RemoteTrackpadEvent] {
        let batch = Array(events.prefix(RemoteTrackpadLimits.maximumEventsPerBatch))
        events.removeFirst(batch.count)
        return batch
    }

    mutating func removeAll() {
        events.removeAll()
    }
}
