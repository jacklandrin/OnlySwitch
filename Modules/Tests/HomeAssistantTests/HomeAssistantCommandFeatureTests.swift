import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

/// Commands and the brightness draft. The stores start connected, so nothing here depends on the connection.
@MainActor
struct HomeAssistantCommandFeatureTests {
    private let clock = TestClock()
    private let fake = FakeHomeAssistant()
    private let generation: UInt64 = 3

    private func makeStore(
        _ entities: HomeAssistantEntity..., phase: HomeAssistantPhase = .connected
    ) throws -> TestStoreOf<HomeAssistantFeature> {
        var state = HomeAssistantFeature.State(server: try server("ha.local"))
        state.generation = generation
        state.phase = phase
        state.hosts = [UUID()]
        state.home.entities = Dictionary(uniqueKeysWithValues: entities.map { ($0.id, $0) })
        let store = TestStore(initialState: state) {
            HomeAssistantFeature()
        } withDependencies: {
            fake.install(in: &$0, clock: clock)
        }
        store.exhaustivity = .off
        return store
    }

    private func light(_ percent: Int?, id: String = "light.lamp") throws -> HomeAssistantEntity {
        var light = try makeEntity(id, state: percent == nil ? .off : .on, colorModes: ["brightness"])
        light.attributes.brightness = percent.map(HomeAssistantBrightness.raw(fromPercent:))
        return light
    }

    private func report(_ event: HomeAssistantUpdate.Event, to store: TestStoreOf<HomeAssistantFeature>) async {
        await store.send(.update(.init(generation: generation, event: event)))
    }

    private func turnOn(_ percent: Int) -> String { "turn_on \(HomeAssistantBrightness.raw(fromPercent: percent))" }

    // MARK: - Calls

    @Test func aTapSendsOneExplicitCall() async throws {
        fake.holdCalls()
        let pump = try makeEntity("switch.pump", state: .on)
        let store = try makeStore(pump)
        await store.send(.actionTapped(pump.id, .turnOff))
        #expect(store.state.inFlight == [pump.id])
        try #require(await reached("The call is sent") { fake.calls.count == 1 })
        #expect(fake.calls == [.init(call: try .make(.turnOff, for: pump), generation: generation)])

        fake.finishCall()
        await store.receive(\.commandFinished)
        #expect(store.state.inFlight.isEmpty)
        #expect(store.state.errors.isEmpty)
        #expect(store.state.home.entities[pump.id] == pump, "Only Home Assistant changes a state")
    }

    @Test(arguments: [
        HomeAssistantPhase.idle, .connecting, .authenticating, .loading, .waiting(attempt: 1, .unreachable),
        .authenticationFailed, .failed(.certificate), .needsToken,
    ])
    func controlsDoNothingUnlessConnected(phase: HomeAssistantPhase) async throws {
        let lamp = try light(50)
        let store = try makeStore(lamp, phase: phase)
        await store.send(.actionTapped(lamp.id, .turnOff))
        await store.send(.brightnessChanged(lamp.id, 20))
        await store.send(.brightnessCommitted(lamp.id))
        await letWorkRun(clock)
        #expect(fake.calls.isEmpty)
        #expect(store.state.drafts.isEmpty)
        #expect(store.state.inFlight.isEmpty)
        #expect(!store.state.canOperate(lamp.id))

        // The same taps work once connected, so the silence above is not accidental.
        await report(.phase(.connected), to: store)
        #expect(store.state.canOperate(lamp.id))
        await store.send(.actionTapped(lamp.id, .turnOff))
        await reached("The call is sent") { fake.services == ["turn_off"] }
    }

    @Test(arguments: [
        ("light.a", HomeAssistantStateValue.on, true), ("switch.a", .off, true), ("switch.a", .unavailable, false),
        ("switch.a", .unknown, false), ("scene.a", .unknown, true), ("button.a", .unknown, true),
        ("script.a", .unavailable, false), ("lock.a", .other("locked"), false), ("sensor.a", .other("21"), false),
    ])
    func operableEntities(id: String, state: HomeAssistantStateValue, expected: Bool) async throws {
        let entity = try makeEntity(id, state: state)
        let store = try makeStore(entity)
        #expect(store.state.canOperate(entity.id) == expected)
        #expect(!store.state.canOperate(try entityID("light.missing")))
    }

    @Test func readOnlyEntitiesAreNeverCalled() async throws {
        let lock = try makeEntity("lock.door", state: .other("locked")), scene = try makeEntity("scene.movie")
        let store = try makeStore(lock, scene)
        for action in [HomeAssistantAction.turnOn, .turnOff, .run, .press, .setBrightness(percent: 50)] {
            await store.send(.actionTapped(lock.id, action))
        }
        await store.send(.actionTapped(scene.id, .run))
        await reached("The scene runs") { fake.calls.map(\.call.entityID) == [scene.id] }
    }

    @Test func onlyTheNewestWishWaitsWhileACallRuns() async throws {
        fake.holdCalls()
        let lamp = try light(nil), other = try makeEntity("switch.pump")
        let store = try makeStore(lamp, other)
        await store.send(.actionTapped(lamp.id, .turnOn))
        await reached("The first call is sent") { fake.services == ["turn_on"] }
        await store.send(.actionTapped(lamp.id, .turnOff))
        await store.send(.actionTapped(lamp.id, .setBrightness(percent: 40)))
        await letWorkRun(clock)
        #expect(fake.services == ["turn_on"])

        fake.finishCall()
        await store.receive(\.commandFinished)
        await reached("Only the newest wish follows") { fake.services == ["turn_on", turnOn(40)] }
        #expect(store.state.inFlight == [lamp.id])

        await store.send(.actionTapped(other.id, .turnOn))
        await reached("Another entity does not wait") { fake.calls.last?.call.entityID == other.id }
        fake.finishCall()
        fake.finishCall()
        await store.receive(\.commandFinished)
        await store.receive(\.commandFinished)
        #expect(store.state.inFlight.isEmpty)
        #expect(fake.calls.count == 3)
    }

    @Test func aRefusedCallShowsAnErrorUntilTheNextOne() async throws {
        fake.holdCalls()
        let pump = try makeEntity("switch.pump")
        let store = try makeStore(pump)
        await store.send(.actionTapped(pump.id, .turnOn))
        await reached("The call is sent") { fake.calls.count == 1 }
        fake.finishCall(.rejected(code: "unauthorized"))
        await store.receive(\.commandFinished)
        #expect(store.state.errors == [pump.id: .rejected(code: "unauthorized")])
        #expect(store.state.inFlight.isEmpty)

        await store.send(.actionTapped(pump.id, .turnOn))
        #expect(store.state.errors.isEmpty)
        await reached("The next call is sent") { fake.calls.count == 2 }
        fake.finishCall()
    }

    @Test func aLostCallIsUnconfirmedAndNeverSentAgain() async throws {
        fake.holdCalls()
        let pump = try makeEntity("switch.pump")
        let store = try makeStore(pump)
        await store.send(.actionTapped(pump.id, .turnOn))
        await reached("The call is sent") { fake.calls.count == 1 }
        await store.send(.actionTapped(pump.id, .turnOff))
        await report(.phase(.waiting(attempt: 1, .unreachable)), to: store)
        fake.finishCall(.unconfirmed)
        await store.receive(\.commandFinished)
        #expect(store.state.errors == [pump.id: .unconfirmed])
        #expect(store.state.inFlight.isEmpty)

        await report(.phase(.connected), to: store)
        await report(.replaced([pump]), to: store)
        await letWorkRun(clock)
        #expect(fake.services == ["turn_on"], "Neither the lost call nor the waiting wish is sent")
        #expect(store.state.errors.isEmpty, "The new state tells the truth")
    }

    @Test func resultsOfAnOlderGenerationAreDropped() async throws {
        fake.holdCalls()
        let pump = try makeEntity("switch.pump")
        let store = try makeStore(pump)
        await store.send(.actionTapped(pump.id, .turnOn))
        #expect(store.state.inFlight == [pump.id])
        await store.send(.commandFinished(pump.id, generation: generation - 1, error: .rejected(code: "old")))
        #expect(store.state.errors.isEmpty)
        #expect(store.state.inFlight == [pump.id])
    }

    @Test func aServerChangeForgetsCommandsAndDrafts() async throws {
        fake.holdCalls()
        let lamp = try light(50)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 20))
        #expect(store.state.drafts[lamp.id] != nil)
        #expect(store.state.inFlight == [lamp.id])
        await store.send(.settings(.delegate(.serverChanged(try server("https://other.example")))))
        #expect(store.state.drafts.isEmpty)
        #expect(store.state.inFlight.isEmpty)
        #expect(store.state.errors.isEmpty)
    }

    // MARK: - Brightness

    @Test(arguments: [(50, 50), (100, 100), (1, 1), (nil, 0)])
    func theSliderShowsTheValueOfHomeAssistant(percent: Int?, expected: Int) throws {
        let lamp = try light(percent)
        let store = try makeStore(lamp, phase: .waiting(attempt: 1, .unreachable))
        #expect(store.state.brightnessPercent(of: lamp.id) == expected)
    }

    @Test func aDragSendsAtMostEvery150MillisecondsAndTheFinalValueAtOnce() async throws {
        let lamp = try light(50)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 10.4))
        await reached("The first value is sent at once") { fake.services == [turnOn(10)] }
        await store.receive(\.commandFinished)
        await store.send(.brightnessChanged(lamp.id, 20))
        await store.send(.brightnessChanged(lamp.id, 30))
        #expect(store.state.brightnessPercent(of: lamp.id) == 30)
        await clock.advance(by: .milliseconds(149))
        #expect(fake.services == [turnOn(10)])
        await clock.advance(by: .milliseconds(1))
        await store.receive(\.throttleEnded)
        await reached("Then only the newest one") { fake.services == [turnOn(10), turnOn(30)] }
        await store.receive(\.commandFinished)

        await store.send(.brightnessChanged(lamp.id, 44))
        await store.send(.brightnessCommitted(lamp.id))
        await reached("The final value does not wait") { fake.services.last == turnOn(44) }
        await store.receive(\.commandFinished)
        await clock.advance(by: .seconds(1))
        #expect(fake.services == [turnOn(10), turnOn(30), turnOn(44)])
    }

    @Test func releasingDoesNotRepeatAValueThatWasSent() async throws {
        let lamp = try light(50)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 30))
        await reached("The value is sent") { fake.calls.count == 1 }
        await store.receive(\.commandFinished)
        await store.send(.brightnessCommitted(lamp.id))
        await clock.advance(by: .seconds(1))
        #expect(fake.services == [turnOn(30)])
    }

    @Test func theFinalValueWaitsForARunningCall() async throws {
        fake.holdCalls()
        let lamp = try light(50)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 10))
        await reached("The first value is sent") { fake.calls.count == 1 }
        await store.send(.brightnessChanged(lamp.id, 20))
        await clock.advance(by: .milliseconds(200))
        await store.send(.brightnessChanged(lamp.id, 0))
        await store.send(.brightnessCommitted(lamp.id))
        await letWorkRun(clock)
        #expect(fake.calls.count == 1)
        fake.finishCall()
        await reached("The final value follows") { fake.services == [turnOn(10), "turn_off"] }
        fake.finishCall()
    }

    @Test func lightsWithoutBrightnessHaveNoSlider() async throws {
        let lamp = try makeEntity("light.plain", state: .on, colorModes: ["onoff"]), dimmable = try light(50)
        let store = try makeStore(lamp, dimmable)
        await store.send(.brightnessChanged(lamp.id, 20))
        await store.send(.brightnessCommitted(lamp.id))
        #expect(store.state.drafts.isEmpty)
        await store.send(.brightnessChanged(dimmable.id, 20))
        await reached("Only the dimmable light is called") { fake.calls.map(\.call.entityID) == [dimmable.id] }
    }

    // MARK: - Drafts

    @Test func valuesOutsideTheRangeAreLimited() async throws {
        let lamp = try light(50)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 140))
        #expect(store.state.drafts[lamp.id] == .init(percent: 100, isDragging: true))
        await store.send(.brightnessChanged(lamp.id, -3))
        #expect(store.state.drafts[lamp.id] == .init(percent: 0, isDragging: true))
    }

    @Test func aDraftHidesEveryValueWhileDragging() async throws {
        let store = try makeStore(try light(50))
        let id = try light(50).id
        await store.send(.brightnessChanged(id, 40))
        for percent in [10, 40, 90] {
            await report(.changed([try light(percent)], removed: []), to: store)
            #expect(store.state.drafts[id] == .init(percent: 40, isDragging: true))
            #expect(store.state.brightnessPercent(of: id) == 40)
        }
        for percent in 41...50 {
            await clock.advance(by: .milliseconds(900))
            await store.send(.brightnessChanged(id, Double(percent)))
        }
        #expect(store.state.drafts[id] == .init(percent: 50, isDragging: true), "A drag that goes on never expires")
    }

    /// Arrow keys do not report the end of editing, nor does a slider that disappears while it is dragged.
    @Test func aDragWhoseEndIsNeverReportedEndsByItself() async throws {
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 79))
        await reached("The first step is sent at once") { fake.services == [turnOn(79)] }
        await store.receive(\.commandFinished)
        await store.send(.brightnessChanged(lamp.id, 78))
        await clock.advance(by: .milliseconds(999))
        #expect(store.state.drafts[lamp.id] == .init(percent: 78, isDragging: true))
        await clock.advance(by: .milliseconds(1))
        await store.receive(\.brightnessCommitted)
        #expect(store.state.drafts[lamp.id] == .init(percent: 78, isDragging: false))
        #expect(fake.services == [turnOn(79), turnOn(78)], "The value was sent during the drag already")

        await clock.advance(by: .seconds(3))
        await store.receive(\.draftExpired)
        await report(.changed([try light(20)], removed: []), to: store)
        #expect(store.state.brightnessPercent(of: lamp.id) == 20)
    }

    /// Lights with a transition report values on the way, which would make the slider jump.
    @Test(arguments: [(10, true), (37, true), (38, false), (40, false), (42, false), (43, true)])
    func aReleasedDraftWaitsForAValueWithin2Points(reported: Int, stays: Bool) async throws {
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 40))
        await store.send(.brightnessCommitted(lamp.id))
        #expect(store.state.drafts[lamp.id] == .init(percent: 40, isDragging: false))
        await report(.changed([try light(reported)], removed: []), to: store)
        #expect((store.state.drafts[lamp.id] != nil) == stays)
        #expect(store.state.brightnessPercent(of: lamp.id) == (stays ? 40 : reported))
    }

    @Test func aDraftAtZeroEndsWhenTheLightIsOff() async throws {
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 0))
        await store.send(.brightnessCommitted(lamp.id))
        #expect(store.state.drafts[lamp.id] == .init(percent: 0, isDragging: false))
        await report(.changed([try light(nil)], removed: []), to: store)
        #expect(store.state.drafts.isEmpty)
    }

    @Test func aReleasedDraftExpiresAfter3Seconds() async throws {
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 40))
        await store.send(.brightnessCommitted(lamp.id))
        await clock.advance(by: .milliseconds(2_999))
        #expect(store.state.drafts[lamp.id] != nil)
        await clock.advance(by: .milliseconds(1))
        await store.receive(\.draftExpired)
        #expect(store.state.drafts.isEmpty)
        #expect(store.state.brightnessPercent(of: lamp.id) == 80)
    }

    /// Nothing is left to wait for, so a scene that dims the light right afterwards must show.
    @Test func aReleasedValueThatWasReportedBeforeIsNotHeldFor3Seconds() async throws {
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 40))
        await store.receive(\.commandFinished)
        await report(.changed([try light(40)], removed: []), to: store)
        await store.send(.brightnessCommitted(lamp.id))
        // A batch with an older value may still be on its way.
        await clock.advance(by: .milliseconds(499))
        #expect(store.state.drafts[lamp.id] != nil)
        await clock.advance(by: .milliseconds(1))
        await store.receive(\.draftExpired)
        await report(.changed([try light(15)], removed: []), to: store)
        #expect(store.state.brightnessPercent(of: lamp.id) == 15)
    }

    /// The report came while the finger was still down, the confirmation after the release.
    @Test func aValueReportedBeforeItsCallEndsIsNotHeldFor3Seconds() async throws {
        fake.holdCalls()
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 40))
        await reached("The value is sent") { fake.calls.count == 1 }
        await report(.changed([try light(40)], removed: []), to: store)
        await store.send(.brightnessCommitted(lamp.id))
        await clock.advance(by: .seconds(1))
        #expect(store.state.drafts[lamp.id] != nil, "The call still runs")
        fake.finishCall()
        await store.receive(\.commandFinished)
        await clock.advance(by: .milliseconds(500))
        await store.receive(\.draftExpired)
        #expect(store.state.drafts.isEmpty)
    }

    @Test func draggingAgainStopsTheExpiry() async throws {
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 40))
        await store.send(.brightnessCommitted(lamp.id))
        await clock.advance(by: .milliseconds(2_500))
        await store.send(.brightnessChanged(lamp.id, 60))
        // Past the 3 s of the first release, but not yet idle.
        await clock.advance(by: .milliseconds(900))
        // An expiry that was already on its way.
        await store.send(.draftExpired(lamp.id))
        #expect(store.state.drafts[lamp.id] == .init(percent: 60, isDragging: true))
    }

    @Test func aFailureEndsAReleasedDraft() async throws {
        fake.holdCalls()
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 40))
        await store.send(.brightnessCommitted(lamp.id))
        #expect(store.state.drafts[lamp.id] != nil)
        await reached("The value is sent") { fake.calls.count == 1 }
        fake.finishCall(.rejected(code: "failed"))
        await store.receive(\.commandFinished)
        #expect(store.state.drafts.isEmpty)
        #expect(store.state.errors == [lamp.id: .rejected(code: "failed")])
    }

    /// The hand is still on the slider. The value that failed was never applied, so it is sent on release.
    @Test func aFailureWhileDraggingKeepsTheDraft() async throws {
        fake.holdCalls()
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 40))
        await reached("The value is sent") { fake.calls.count == 1 }
        fake.finishCall(.rejected(code: "failed"))
        await store.receive(\.commandFinished)
        #expect(store.state.drafts[lamp.id] == .init(percent: 40, isDragging: true))
        await store.send(.brightnessCommitted(lamp.id))
        await reached("The final value is sent") { fake.services == [turnOn(40), turnOn(40)] }
        fake.finishCall()
    }

    @Test(arguments: [true, false])
    func aDraftEndsWithItsEntityOrTheConnection(entityIsRemoved: Bool) async throws {
        let lamp = try light(80)
        let store = try makeStore(lamp)
        await store.send(.brightnessChanged(lamp.id, 40))
        #expect(store.state.drafts[lamp.id] != nil)
        await report(
            entityIsRemoved ? .changed([], removed: [lamp.id]) : .phase(.waiting(attempt: 1, .unreachable)), to: store
        )
        #expect(store.state.drafts.isEmpty)
    }
}
