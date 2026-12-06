import Foundation
import Testing
@testable import RemoteCore

struct RemoteTrackpadContractTests {
    @Test(arguments: [
        RemoteMessage.trackpadEvents([
            .move(dx: 1.5, dy: -2),
            .scroll(dx: 0, dy: 12, phase: .began),
            .scroll(dx: 1, dy: 2, phase: .changed),
            .scroll(dx: 0, dy: 0, phase: .ended),
            .scroll(dx: 0, dy: 3, phase: .momentum),
            .scroll(dx: 0, dy: 0, phase: .momentumEnded),
            .click(button: .right, count: 1),
            .click(button: .left, count: 2),
            .buttonDown(.left),
            .buttonUp(.left),
            .zoom(step: -1),
            .zoom(step: 1),
            .system(.missionControl),
            .system(.appExpose),
            .system(.previousSpace),
            .system(.nextSpace),
        ]),
        RemoteMessage.trackpadEvents([]),
        RemoteMessage.trackpadStatusRequest(prompt: true),
        RemoteMessage.trackpadStatusRequest(prompt: false),
        RemoteMessage.trackpadStatus(.init(accessibilityGranted: false)),
        RemoteMessage.trackpadStatus(.init(accessibilityGranted: true)),
    ])
    func messagesRoundTrip(_ message: RemoteMessage) throws {
        let data = try JSONEncoder().encode(message)
        #expect(try JSONDecoder().decode(RemoteMessage.self, from: data) == message)
    }

    @Test func statusRequestEncodesPromptInPayload() throws {
        let data = try JSONEncoder().encode(RemoteMessage.trackpadStatusRequest(prompt: true))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["type"] as? String == "trackpadStatusRequest")
        let payload = try #require(object["payload"] as? [String: Any])
        #expect(payload["prompt"] as? Bool == true)
    }

    @Test func sanitizedDropsNonFiniteAndClamps() {
        let events: [RemoteTrackpadEvent] = [
            .move(dx: .nan, dy: 0),
            .move(dx: 0, dy: .infinity),
            .scroll(dx: -.infinity, dy: 0, phase: .changed),
            .move(dx: 99_999, dy: -99_999),
            .scroll(dx: -5_000, dy: 5_000, phase: .momentum),
            .click(button: .left, count: 9),
            .click(button: .right, count: 0),
            .zoom(step: 0),
            .zoom(step: 5),
            .zoom(step: -3),
            .buttonDown(.left),
            .buttonUp(.left),
            .system(.nextSpace),
        ]
        #expect(RemoteTrackpadLimits.sanitized(events) == [
            .move(dx: 4_000, dy: -4_000),
            .scroll(dx: -4_000, dy: 4_000, phase: .momentum),
            .click(button: .left, count: 3),
            .click(button: .right, count: 1),
            .zoom(step: 1),
            .zoom(step: -1),
            .buttonDown(.left),
            .buttonUp(.left),
            .system(.nextSpace),
        ])
    }

    @Test func sanitizedKeepsValidEventsUnchanged() {
        let events: [RemoteTrackpadEvent] = [
            .move(dx: 3.25, dy: -1),
            .scroll(dx: 0, dy: 10, phase: .began),
            .click(button: .left, count: 2),
            .zoom(step: 1),
        ]
        #expect(RemoteTrackpadLimits.sanitized(events) == events)
    }

    @Test func sanitizedTruncatesBatchPreservingOrder() {
        let events = (0..<100).map { RemoteTrackpadEvent.move(dx: Double($0), dy: 0) }
        let sanitized = RemoteTrackpadLimits.sanitized(events)
        #expect(sanitized.count == RemoteTrackpadLimits.maximumEventsPerBatch)
        #expect(sanitized == Array(events.prefix(RemoteTrackpadLimits.maximumEventsPerBatch)))
    }

    @Test func capabilityRequiresMinorTwelve() {
        #expect(RemoteProtocolVersion(major: 1, minor: 11).supportsTrackpadRemote == false)
        #expect(RemoteProtocolVersion(major: 1, minor: 12).supportsTrackpadRemote)
        #expect(RemoteProtocolVersion.current == .init(major: 1, minor: 12))
        #expect(RemoteProtocolVersion.current.supportsTrackpadRemote)
        #expect(RemoteProtocolVersion.current.negotiated(with: .init(major: 1, minor: 11))?.supportsTrackpadRemote == false)
    }
}
