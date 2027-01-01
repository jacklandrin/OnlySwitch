import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteReviewDemoHomeAssistantTests {
    private let subscription = RemoteHomeAssistantSubscription(id: UUID(), scope: .all)

    private func command(_ entityID: String, _ action: RemoteHomeAssistantCommand.Action) -> RemoteHomeAssistantCommand {
        .init(requestID: UUID(), entityID: entityID, action: action)
    }

    @Test func theHomeShowsEveryKindOfDevice() throws {
        let entities = RemoteReviewDemoHomeAssistant().entities
        #expect(Set(entities.compactMap(\.section)).count == 2)
        #expect(entities.allSatisfy { $0.section != nil && $0.isSelected && $0.name.isEmpty == false })
        #expect(entities.allSatisfy { RemoteCustomizeModuleKind(persistentID: "ha.\($0.id)") == .homeAssistant(entityID: $0.id) })
        #expect(Set(entities.map(\.id)).count == entities.count)
        #expect(entities.contains { $0.control == .dimmableLight && $0.canOperate })
        #expect(entities.contains { $0.control == .toggle && $0.canOperate })
        #expect(entities.contains { $0.control == .run && $0.id.hasPrefix("scene.") })
        #expect(entities.filter { $0.control == .readOnly && $0.state != "unavailable" }.count == 2)
        let unavailable = entities.filter { $0.state == "unavailable" }
        #expect(unavailable.count == 1)
        #expect(unavailable.allSatisfy { $0.canOperate == false })
    }

    @Test func aSnapshotHasWhatTheScopeAsksFor() throws {
        let demo = RemoteReviewDemoHomeAssistant()
        #expect(demo.snapshot(for: subscription) == .init(subscriptionID: subscription.id, status: .connected, entities: demo.entities))
        let last = try #require(demo.entities.last)
        let some = RemoteHomeAssistantSubscription(id: UUID(), scope: .entities([last.id, "light.unknown"]))
        #expect(demo.snapshot(for: some) == .init(subscriptionID: some.id, status: .connected, entities: [last]))
        #expect(demo.snapshot(for: .init(id: UUID(), scope: .none)) == nil)
    }

    @Test func commandsChangeTheHome() throws {
        var demo = RemoteReviewDemoHomeAssistant()
        let lamp = try #require(demo.entities.first { $0.control == .dimmableLight && $0.canOperate })
        let plug = try #require(demo.entities.first { $0.control == .toggle && $0.canOperate })
        func entity(_ id: String) -> RemoteHomeAssistantEntity? { demo.entities.first { $0.id == id } }

        #expect(demo.perform(command(lamp.id, .setBrightness(percent: 25, isFinal: true))).failure == nil)
        #expect(entity(lamp.id)?.brightness == 25)
        #expect(entity(lamp.id)?.state == "on")
        #expect(demo.perform(command(lamp.id, .turnOff)).failure == nil)
        #expect(entity(lamp.id)?.state == "off")
        #expect(entity(lamp.id)?.brightness == 0)
        #expect(demo.perform(command(lamp.id, .turnOn)).failure == nil)
        #expect(entity(lamp.id)?.state == "on")
        #expect((entity(lamp.id)?.brightness ?? 0) > 0)
        #expect(demo.perform(command(lamp.id, .setBrightness(percent: 0, isFinal: true))).failure == nil)
        #expect(entity(lamp.id)?.state == "off")
        for action in [RemoteHomeAssistantCommand.Action.turnOn, .turnOff] {
            #expect(demo.perform(command(plug.id, action)).failure == nil)
            #expect(entity(plug.id)?.state == (action == .turnOn ? "on" : "off"))
        }
    }

    @Test func refusalsAreThoseOfTheMac() throws {
        var demo = RemoteReviewDemoHomeAssistant()
        let before = demo
        let sensor = try #require(demo.entities.first { $0.control == .readOnly && $0.state != "unavailable" })
        let unavailable = try #require(demo.entities.first { $0.state == "unavailable" })
        let unknown = command("light.unknown", .turnOn)
        #expect(demo.perform(unknown) == .init(requestID: unknown.requestID, failure: .notFound))
        #expect(demo.perform(command(sensor.id, .turnOn)).failure == .notSupported)
        #expect(demo.perform(command(unavailable.id, .turnOn)).failure == .unavailable)
        #expect(demo == before)
    }

    @Test(.timeLimit(.minutes(1)))
    func theDemoAnswersLikeAMac() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let connection = RemoteConnectionClient.reviewDemo(runtime: runtime)
        let demo = RemoteReviewDemoHomeAssistant()
        // Without these the stream below would wait for the time limit.
        let plug = try #require(demo.entities.first { $0.control == .toggle && $0.canOperate })
        try #require(demo.snapshot(for: subscription) != nil)
        var events = connection.events().makeAsyncIterator()

        func next() async -> RemoteConnectionEvent? {
            while let event = await events.next() {
                switch event {
                case .homeAssistant, .homeAssistantResult: return event
                default: continue
                }
            }
            return nil
        }
        try await connection.setHomeAssistantSubscription(subscription)
        let macID = RemoteReviewDemoRuntime.studioMacID
        #expect(await next() == .homeAssistant(macID, .init(
            subscriptionID: subscription.id, status: .connected, entities: demo.entities
        )))

        let turnOn = command(plug.id, plug.state == "on" ? .turnOff : .turnOn)
        try await connection.sendHomeAssistant(turnOn)
        #expect(await next() == .homeAssistantResult(macID, .init(requestID: turnOn.requestID, failure: nil)))
        guard case let .homeAssistant(_, changed)? = await next() else {
            Issue.record("The change must be published.")
            return
        }
        #expect(changed.entities.first { $0.id == plug.id }?.state != plug.state)
    }
}
