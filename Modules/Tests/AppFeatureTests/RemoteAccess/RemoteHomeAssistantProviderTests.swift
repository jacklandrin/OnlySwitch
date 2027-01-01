import ComposableArchitecture
import Foundation
@testable import HomeAssistant
import RemoteCore
import Testing
@testable import AppFeature

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteHomeAssistantProviderTests {
    private func connected(
        ticked: [String] = ["light.lamp", "switch.pump"]
    ) throws -> RemoteHomeAssistantFixture {
        let fixture = try RemoteHomeAssistantFixture(ticked: ticked)
        fixture.connect([
            try haEntity("light.lamp", "Lamp", state: .on, raw: 128), try haEntity("switch.pump", "Pump"),
            try haEntity("switch.other", "Other"), try haEntity("lock.door", "Door", state: .other("locked")),
        ])
        return fixture
    }

    // MARK: - Host

    /// Registered synchronously, so an end that follows at once always finds it.
    @Test func aPeerIsOneHostFromSubscribingToUnsubscribing() throws {
        let fixture = try RemoteHomeAssistantFixture(ticked: ["light.lamp"])
        let provider = fixture.provider
        let peers = [UUID(), UUID()]
        for scope in [RemoteHomeAssistantScope.all, .entities(["light.lamp"]), .all] {
            provider.subscribe(peerID: peers[0], .init(id: UUID(), scope: scope))
            #expect(fixture.store.hosts.count == 1)
        }
        #expect(fixture.store.phase == .connecting, "The phone alone makes the Mac connect")
        provider.subscribe(peerID: peers[1], .init(id: UUID(), scope: .all))
        #expect(fixture.store.hosts.count == 2)
        // The session reports its end in more than one place.
        for _ in 0..<2 {
            provider.unsubscribe(peerID: peers[0])
            #expect(fixture.store.hosts.count == 1)
        }
        provider.unsubscribe(peerID: peers[1])
        #expect(fixture.store.hosts.isEmpty)
    }

    @Test func anEmptyScopeRegistersNothing() async throws {
        let fixture = try RemoteHomeAssistantFixture()
        let peer = UUID()
        fixture.provider.subscribe(peerID: peer, .init(id: UUID(), scope: .all))
        #expect(fixture.store.hosts.count == 1)
        fixture.provider.subscribe(peerID: peer, .init(id: UUID(), scope: .none))
        #expect(fixture.store.hosts.isEmpty)
        #expect(await fixture.provider.nextSnapshot(peerID: peer) == nil)
    }

    @Test func unsubscribingEndsAWaitingReader() async throws {
        let fixture = try connected()
        let phone = RemoteHomeAssistantPhone(fixture.provider)
        await phone.subscribe(.all)
        await fixture.pass(until: { phone.snapshots.count == 1 })
        fixture.provider.unsubscribe(peerID: phone.id)
        await fixture.pass(until: { phone.hasEnded })
        #expect(phone.snapshots.count == 1)
    }

    /// Ending the reader alone keeps the host: the session changes its scope this way.
    @Test func aCancelledReaderEndsWithoutWaitingAndKeepsTheHost() async throws {
        let fixture = try connected()
        let hosts = fixture.store.hosts.count
        let phone = RemoteHomeAssistantPhone(fixture.provider)
        await phone.subscribe(.all)
        await fixture.pass(until: { phone.snapshots.count == 1 })
        // Time stands still.
        await phone.stopReading()
        #expect(phone.hasEnded)
        #expect(fixture.store.hosts.count == hosts + 1)
    }

    // MARK: - Stream

    @Test func theFirstSnapshotComesAtOnceAndUnchangedOnesNever() async throws {
        let fixture = try connected()
        let phone = RemoteHomeAssistantPhone(fixture.provider)
        let subscription = await phone.subscribe(.all)
        await eventually { phone.snapshots.count == 1 }
        #expect(phone.snapshots.first?.subscriptionID == subscription)
        #expect(phone.snapshots.first?.entities.map(\.id) == ["light.lamp", "switch.pump"])

        // Neither time nor a change outside the scope is news.
        fixture.change(try haEntity("switch.other", "Other", state: .on))
        await fixture.passIdleTime()
        #expect(phone.snapshots.count == 1)
    }

    @Test func changesWithinAnIntervalBecomeOneSnapshot() async throws {
        let fixture = try connected()
        let phone = RemoteHomeAssistantPhone(fixture.provider)
        await phone.subscribe(.all)
        await eventually { phone.snapshots.count == 1 }
        for raw in [20, 90, 255] { fixture.change(try haEntity("light.lamp", "Lamp", state: .on, raw: raw)) }
        await drainMainActor()
        await fixture.clock.advance(by: .milliseconds(499))
        await drainMainActor()
        #expect(phone.snapshots.count == 1)
        await fixture.pass(until: { phone.snapshots.count == 2 })
        #expect(phone.shown("light.lamp")?.brightness == 100)
        await fixture.passIdleTime()
        #expect(phone.snapshots.count == 2)
    }

    /// A phone on a slow connection asks late, and nothing waits for it meanwhile.
    @Test func aSlowPhoneGetsTheNewestValueAndNoBacklog() async throws {
        let fixture = try connected()
        let peer = UUID()
        fixture.provider.subscribe(peerID: peer, .init(id: UUID(), scope: .all))
        _ = try #require(await fixture.provider.nextSnapshot(peerID: peer))
        for raw in stride(from: 5, through: 255, by: 50) {
            fixture.change(try haEntity("light.lamp", "Lamp", state: .on, raw: raw))
            await fixture.passIdleTime()
        }
        let phone = LockIsolated<[RemoteHomeAssistantSnapshot]>([])
        let reader = Task {
            while let next = await fixture.provider.nextSnapshot(peerID: peer) { phone.withValue { $0.append(next) } }
        }
        defer { reader.cancel() }
        await fixture.pass(until: { phone.value.isEmpty == false })
        await fixture.passIdleTime()
        #expect(phone.value.count == 1)
        #expect(phone.value.first?.entities.first?.brightness == 100)
    }

    @Test func anotherScopeIsAnsweredAtOnceEvenWithTheSameEntities() async throws {
        let fixture = try connected()
        let phone = RemoteHomeAssistantPhone(fixture.provider)
        await phone.subscribe(.all)
        await eventually { phone.snapshots.count == 1 }
        let second = await phone.subscribe(.entities(["switch.other"]))
        await eventually { phone.snapshots.count == 2 }
        #expect(phone.snapshots.last?.subscriptionID == second)
        #expect(phone.snapshots.last?.entities.map(\.id) == ["switch.other"])
        let third = await phone.subscribe(.entities(["switch.other"]))
        await eventually { phone.snapshots.count == 3 }
        #expect(phone.snapshots.last?.subscriptionID == third)
    }

    @Test func everyPhoneHasItsOwnScope() async throws {
        let fixture = try connected()
        let tab = RemoteHomeAssistantPhone(fixture.provider), modules = RemoteHomeAssistantPhone(fixture.provider)
        await tab.subscribe(.all)
        await modules.subscribe(.entities(["switch.other"]))
        await eventually { tab.snapshots.count == 1 && modules.snapshots.count == 1 }
        fixture.change(try haEntity("switch.other", "Other", state: .on))
        await fixture.pass(until: { modules.shown("switch.other")?.state == "on" })
        await fixture.passIdleTime()
        #expect(tab.snapshots.count == 1)
        #expect(tab.shown("switch.other") == nil)
    }

    // MARK: - Selection and connection

    @Test func tickingAndUntickingReachesThePhone() async throws {
        let fixture = try connected()
        let tab = RemoteHomeAssistantPhone(fixture.provider), modules = RemoteHomeAssistantPhone(fixture.provider)
        await tab.subscribe(.all)
        await modules.subscribe(.entities(["switch.pump"]))
        await eventually { tab.snapshots.count == 1 && modules.snapshots.count == 1 }
        fixture.store.send(.entitySelectionToggled(try haID("switch.other")))
        await fixture.pass(until: { tab.shown("switch.other") != nil })

        fixture.store.send(.entitySelectionToggled(try haID("switch.pump")))
        await fixture.pass(until: { tab.snapshots.last?.entities.map(\.id) == ["light.lamp", "switch.other"] })
        // The placed one stays and can be used, but is not offered again.
        await fixture.pass(until: { modules.shown("switch.pump")?.isSelected == false })
        #expect(modules.shown("switch.pump")?.canOperate == true)
    }

    @Test func losingTheConnectionAndAnotherServerReachThePhone() async throws {
        let fixture = try connected()
        let phone = RemoteHomeAssistantPhone(fixture.provider)
        await phone.subscribe(.all)
        await eventually { phone.snapshots.last?.status == .connected }
        fixture.report(.phase(.waiting(attempt: 1, .unreachable)))
        await fixture.pass(until: { phone.snapshots.last?.status == .offline })
        #expect(phone.snapshots.last?.entities.count == 2)

        let other = try HomeAssistantServer.parse("https://other.example")
        fixture.store.send(.settings(.delegate(.serverChanged(other))))
        await fixture.pass(until: { phone.snapshots.last?.status == .connecting })
        #expect(phone.snapshots.last?.entities.isEmpty == true)
        fixture.deliver([try haEntity("light.lamp", "Other Lamp")])
        await fixture.pass(until: { phone.shown("light.lamp")?.name == "Other Lamp" })

        fixture.store.send(.settings(.delegate(.serverChanged(nil))))
        await fixture.pass(until: { phone.snapshots.last?.status == .notConfigured })
    }
}
