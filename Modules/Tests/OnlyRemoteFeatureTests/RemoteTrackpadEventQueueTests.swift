import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteTrackpadEventQueueTests {
    private func queue(_ events: [RemoteTrackpadEvent]) -> RemoteTrackpadEventQueue {
        var queue = RemoteTrackpadEventQueue()
        for event in events { queue.append(event) }
        return queue
    }

    @Test func consecutiveMovesMerge() {
        let q = queue([.move(dx: 1, dy: 2), .move(dx: 3, dy: -4), .move(dx: 0.5, dy: 0)])
        #expect(q.events == [.move(dx: 4.5, dy: -2)])
    }

    @Test func movesDoNotMergeAcrossDiscreteEvents() {
        let q = queue([
            .move(dx: 1, dy: 0),
            .click(button: .left, count: 1),
            .move(dx: 2, dy: 0),
            .buttonDown(.left),
            .move(dx: 3, dy: 0),
            .move(dx: 4, dy: 0),
            .buttonUp(.left),
        ])
        #expect(q.events == [
            .move(dx: 1, dy: 0),
            .click(button: .left, count: 1),
            .move(dx: 2, dy: 0),
            .buttonDown(.left),
            .move(dx: 7, dy: 0),
            .buttonUp(.left),
        ])
    }

    @Test func discreteEventsNeverMerge() {
        let events: [RemoteTrackpadEvent] = [
            .click(button: .left, count: 1),
            .click(button: .left, count: 1),
            .zoom(step: 1),
            .zoom(step: 1),
            .system(.nextSpace),
            .system(.nextSpace),
        ]
        #expect(queue(events).events == events)
    }

    @Test func changedAndMomentumScrollsMergeButPhaseBoundariesDoNot() {
        let q = queue([
            .scroll(dx: 0, dy: 1, phase: .began),
            .scroll(dx: 0, dy: 2, phase: .began),
            .scroll(dx: 1, dy: 3, phase: .changed),
            .scroll(dx: 1, dy: 4, phase: .changed),
            .scroll(dx: 0, dy: 0, phase: .ended),
            .scroll(dx: 0, dy: 0, phase: .ended),
            .scroll(dx: 0, dy: 5, phase: .momentum),
            .scroll(dx: 0, dy: 6, phase: .momentum),
            .scroll(dx: 0, dy: 0, phase: .momentumEnded),
            .scroll(dx: 0, dy: 0, phase: .momentumEnded),
        ])
        #expect(q.events == [
            .scroll(dx: 0, dy: 1, phase: .began),
            .scroll(dx: 0, dy: 2, phase: .began),
            .scroll(dx: 2, dy: 7, phase: .changed),
            .scroll(dx: 0, dy: 0, phase: .ended),
            .scroll(dx: 0, dy: 0, phase: .ended),
            .scroll(dx: 0, dy: 11, phase: .momentum),
            .scroll(dx: 0, dy: 0, phase: .momentumEnded),
            .scroll(dx: 0, dy: 0, phase: .momentumEnded),
        ])
    }

    @Test func movesAndScrollsDoNotMergeWithEachOther() {
        let q = queue([
            .move(dx: 1, dy: 1),
            .scroll(dx: 0, dy: 2, phase: .changed),
            .move(dx: 1, dy: 1),
        ])
        #expect(q.events.count == 3)
    }

    @Test func takeBatchRespectsLimitAndOrder() {
        // Alternate clicks so nothing merges.
        let events = (0..<150).map { index -> RemoteTrackpadEvent in
            index.isMultiple(of: 2) ? .click(button: .left, count: 1) : .zoom(step: index % 4 == 1 ? 1 : -1)
        }
        var q = queue(events)
        let limit = RemoteTrackpadLimits.maximumEventsPerBatch

        let first = q.takeBatch()
        #expect(first == Array(events[0..<limit]))
        let second = q.takeBatch()
        #expect(second == Array(events[limit..<(2 * limit)]))
        let third = q.takeBatch()
        #expect(third == Array(events[(2 * limit)...]))
        #expect(q.isEmpty)
        #expect(q.takeBatch().isEmpty)
    }

    @Test func takeBatchThenAppendStartsFresh() {
        var q = queue([.move(dx: 1, dy: 0)])
        #expect(q.takeBatch() == [.move(dx: 1, dy: 0)])
        q.append(.move(dx: 2, dy: 0))
        #expect(q.events == [.move(dx: 2, dy: 0)])
    }

    @Test func removeAllEmptiesTheQueue() {
        var q = queue([.move(dx: 1, dy: 0), .click(button: .right, count: 1)])
        q.removeAll()
        #expect(q.isEmpty)
        #expect(q.events.isEmpty)
    }
}
