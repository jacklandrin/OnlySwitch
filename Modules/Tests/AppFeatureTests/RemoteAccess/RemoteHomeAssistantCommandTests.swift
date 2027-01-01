import ComposableArchitecture
import Foundation
@testable import HomeAssistant
import RemoteCore
import Testing
@testable import AppFeature

/// What a phone may do, and the one result of every command.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteHomeAssistantCommandTests {
    private let fixture: RemoteHomeAssistantFixture
    private let phone: RemoteHomeAssistantPhone

    /// Ticked: a lamp, a lamp without brightness, a scene, a button, a lock and a broken switch.
    init() throws {
        fixture = try RemoteHomeAssistantFixture(ticked: [
            "light.lamp", "light.plain", "scene.movie", "button.bell", "lock.door", "switch.broken",
        ])
        fixture.connect([
            try haEntity("light.lamp", state: .on, raw: 128), try haEntity("light.plain"),
            try haEntity("scene.movie", state: .unknown), try haEntity("button.bell", state: .unknown),
            try haEntity("lock.door", state: .other("locked")), try haEntity("switch.broken", state: .unavailable),
            try haEntity("switch.unticked"),
        ])
        phone = RemoteHomeAssistantPhone(fixture.provider)
    }

    private func result(
        _ action: RemoteHomeAssistantCommand.Action, _ entityID: String
    ) async -> RemoteHomeAssistantCommandResult.Failure?? {
        let count = phone.results.count
        let request = phone.send(action, to: entityID)
        await eventually { phone.results.count > count }
        guard phone.results.count == count + 1, let result = phone.results.last, result.requestID == request else {
            return nil
        }
        return .some(result.failure)
    }

    // MARK: - Permission

    @Test(arguments: [
        ("light.lamp", .turnOff, "light.lamp turn_off"), ("light.plain", .turnOn, "light.plain turn_on"),
        ("scene.movie", .run, "scene.movie turn_on"), ("button.bell", .press, "button.bell press"),
        ("light.lamp", .setBrightness(percent: 100, isFinal: true), "light.lamp turn_on 255"),
        ("light.lamp", .setBrightness(percent: 0, isFinal: true), "light.lamp turn_off"),
    ] as [(String, RemoteHomeAssistantCommand.Action, String)])
    func tickedEntitiesCanBeOperated(id: String, action: RemoteHomeAssistantCommand.Action, call: String) async {
        await phone.subscribe(.all)
        #expect(await result(action, id) == .some(nil))
        #expect(fixture.calls == [call])
    }

    /// Ticked ones do not depend on the scope, so a last value still counts while the phone leaves the tab.
    @Test(arguments: [RemoteHomeAssistantScope.none, .entities(["switch.unticked"])])
    func tickedEntitiesNeedNoScope(scope: RemoteHomeAssistantScope) async {
        await phone.subscribe(scope)
        #expect(await result(.turnOff, "light.lamp") == .some(nil))
        #expect(fixture.calls == ["light.lamp turn_off"])
    }

    @Test(arguments: [
        (RemoteHomeAssistantScope.none, false), (.all, false), (.entities(["light.lamp"]), false),
        (.entities(["switch.unticked"]), true), (.all(and: ["switch.unticked"]), true),
    ])
    func anUntickedEntityMustBeInTheScope(scope: RemoteHomeAssistantScope, isAccepted: Bool) async {
        await phone.subscribe(scope)
        #expect(await result(.turnOn, "switch.unticked") == .some(isAccepted ? nil : .notFound))
        #expect(fixture.calls == (isAccepted ? ["switch.unticked turn_on"] : []))
    }

    @Test func thePresentScopeOfThisPhoneCounts() async {
        let other = RemoteHomeAssistantPhone(fixture.provider)
        await other.subscribe(.entities(["switch.unticked"]))
        await phone.subscribe(.entities(["switch.unticked"]))
        #expect(await result(.turnOn, "switch.unticked") == .some(nil))
        await phone.subscribe(.entities(["light.lamp"]))
        #expect(await result(.turnOn, "switch.unticked") == .some(.notFound))
        fixture.provider.unsubscribe(peerID: phone.id)
        #expect(await result(.turnOn, "switch.unticked") == .some(.notFound))
        #expect(fixture.calls.count == 1)
    }

    @Test(arguments: [
        ("lock.door", .turnOn, .notSupported), ("lock.door", .unsupported, .notSupported),
        ("light.lamp", .unsupported, .notSupported), ("light.lamp", .press, .notSupported),
        ("light.lamp", .run, .notSupported), ("scene.movie", .turnOn, .notSupported),
        ("light.plain", .setBrightness(percent: 5, isFinal: true), .notSupported),
        ("light.plain", .setBrightness(percent: 5, isFinal: false), .notSupported),
        ("switch.broken", .turnOn, .unavailable),
        ("light.gone", .turnOn, .notFound), ("no id", .turnOn, .notFound), ("", .run, .notFound),
    ] as [(String, RemoteHomeAssistantCommand.Action, RemoteHomeAssistantCommandResult.Failure)])
    func everythingElseIsRefusedWithAReason(
        id: String, action: RemoteHomeAssistantCommand.Action, failure: RemoteHomeAssistantCommandResult.Failure
    ) async {
        await phone.subscribe(.entities(["light.gone", "no id", ""]))
        #expect(await result(action, id) == .some(failure))
        #expect(fixture.calls.isEmpty)
        #expect(fixture.store.drafts.isEmpty)
    }

    @Test(arguments: [
        HomeAssistantPhase.connecting, .loading, .waiting(attempt: 1, .unreachable), .authenticationFailed,
    ])
    func withoutAConnectionNothingIsSentNorKept(phase: HomeAssistantPhase) async {
        await phone.subscribe(.all)
        fixture.report(.phase(phase))
        #expect(await result(.turnOff, "light.lamp") == .some(.notConnected))
        #expect(await result(.setBrightness(percent: 9, isFinal: false), "light.lamp") == .some(.notConnected))
        fixture.report(.phase(.connected))
        await fixture.passIdleTime()
        #expect(fixture.calls.isEmpty)
    }

    // MARK: - Result

    @Test(arguments: [
        (nil, nil), (.rejected(code: "secret"), .rejected), (.unconfirmed, .unconfirmed), (.notConnected, .notConnected),
        (.unavailable, .unavailable), (.notSupported, .notSupported), (.invalidValue, .notSupported),
    ] as [(HomeAssistantCommandError?, RemoteHomeAssistantCommandResult.Failure?)])
    func theResultComesWhenHomeAssistantAnswered(
        error: HomeAssistantCommandError?, failure: RemoteHomeAssistantCommandResult.Failure?
    ) async {
        await phone.subscribe(.all)
        fixture.holdCalls()
        let request = phone.send(.turnOff, to: "light.lamp")
        await eventually { fixture.calls.count == 1 }
        await drainMainActor()
        #expect(phone.results.isEmpty)
        fixture.finishCall(error)
        await eventually { phone.results.isEmpty == false }
        await drainMainActor()
        #expect(phone.results == [.init(requestID: request, failure: failure)])
    }

    /// An entity has one running call and one waiting wish. A wish that is replaced gets a result as well.
    @Test func everyCommandGetsOneResultAlsoIfANewerOneReplacesIt() async {
        await phone.subscribe(.all)
        fixture.holdCalls()
        let requests = [
            phone.send(.turnOff, to: "light.lamp"), phone.send(.turnOn, to: "light.lamp"),
            phone.send(.turnOff, to: "light.lamp"), phone.send(.turnOn, to: "light.lamp"),
        ]
        await eventually { fixture.calls.count == 1 }
        fixture.finishCall()
        await eventually { fixture.calls.count == 2 }
        await drainMainActor()
        #expect(phone.results.isEmpty)
        fixture.finishCall(.rejected(code: "x"))
        await eventually { phone.results.count == 4 }
        await drainMainActor()
        #expect(phone.results.count == 4)
        #expect(Set(phone.results.map(\.requestID)) == Set(requests))
        #expect(phone.results.allSatisfy { $0.failure == .rejected }, "The outcome of the newest call")
        #expect(fixture.calls == ["light.lamp turn_off", "light.lamp turn_on"])
    }

    @Test func aSlowEntityDelaysNoOther() async {
        await phone.subscribe(.all)
        fixture.holdCalls()
        let slow = phone.send(.turnOff, to: "light.lamp")
        await eventually { fixture.calls.count == 1 }
        let quick = phone.send(.turnOn, to: "light.plain")
        await eventually { fixture.calls.count == 2 }
        fixture.finishCall(newest: true)
        await eventually { phone.results.isEmpty == false }
        #expect(phone.results.map(\.requestID) == [quick])
        fixture.finishCall()
        await eventually { phone.results.count == 2 }
        #expect(phone.results.last?.requestID == slow)
    }

    /// Both forget the running call in the session, which must not look like a success.
    @Test(arguments: [nil, "https://other.example"])
    func anotherServerMakesARunningCommandUnconfirmed(address: String?) async throws {
        await phone.subscribe(.all)
        fixture.holdCalls()
        let request = phone.send(.turnOff, to: "light.lamp")
        await eventually { fixture.calls.count == 1 }
        fixture.store.send(.settings(.delegate(.serverChanged(try address.map(HomeAssistantServer.parse)))))
        await eventually { phone.results.isEmpty == false }
        fixture.finishCall()
        await drainMainActor()
        #expect(phone.results == [.init(requestID: request, failure: .unconfirmed)])
    }

    /// A removed entity loses its error in the session before the phone could read it.
    @Test func aResultSurvivesTheRemovalOfTheEntity() async throws {
        await phone.subscribe(.all)
        fixture.holdCalls()
        phone.send(.turnOff, to: "light.lamp")
        await eventually { fixture.calls.count == 1 }
        fixture.report(.changed([], removed: [try haID("light.lamp")]))
        fixture.finishCall(.unconfirmed)
        await eventually { phone.results.isEmpty == false }
        #expect(phone.results.map(\.failure) == [.unconfirmed])
    }

    @Test func unsubscribingNeitherStopsACommandNorItsResult() async {
        await phone.subscribe(.all)
        fixture.holdCalls()
        phone.send(.turnOff, to: "light.lamp")
        await eventually { fixture.calls.count == 1 }
        fixture.provider.unsubscribe(peerID: phone.id)
        fixture.finishCall()
        await eventually { phone.results.isEmpty == false }
        #expect(phone.results.map(\.failure) == [nil])
    }

    /// A wish that waits can be given up by the session. It must not count as the success of the call before it.
    @Test(arguments: [true, false])
    func aWishThatWasNeverSentIsNoSuccess(isDisconnected: Bool) async throws {
        await phone.subscribe(.all)
        fixture.holdCalls()
        phone.send(.turnOff, to: "light.lamp")
        await eventually { fixture.calls.count == 1 }
        phone.send(.turnOn, to: "light.lamp")
        if isDisconnected {
            fixture.report(.phase(.waiting(attempt: 1, .unreachable)))
        } else {
            fixture.change(try haEntity("light.lamp", state: .unavailable))
        }
        fixture.finishCall()
        await eventually { phone.results.count == 2 }
        let failure: RemoteHomeAssistantCommandResult.Failure = isDisconnected ? .notConnected : .unavailable
        #expect(phone.results.map(\.failure) == [failure, failure])
        #expect(fixture.calls.count == 1)
    }

    /// The entity comes back while the first call still runs, and a newer wish succeeds.
    @Test func aWishAfterOneThatWasGivenUpCounts() async throws {
        await phone.subscribe(.all)
        fixture.holdCalls()
        phone.send(.turnOff, to: "light.lamp")
        await eventually { fixture.calls.count == 1 }
        phone.send(.turnOn, to: "light.lamp")
        fixture.report(.changed([], removed: [try haID("light.lamp")]))
        fixture.change(try haEntity("light.lamp", state: .on, raw: 128))
        phone.send(.turnOff, to: "light.lamp")
        fixture.finishCall()
        await eventually { fixture.calls.count == 2 }
        fixture.finishCall()
        await eventually { phone.results.count == 3 }
        #expect(phone.results.map(\.failure) == [nil, nil, nil])
    }

    // MARK: - Brightness

    /// A drag goes through the same draft as on the Mac, and its values do not wait for Home Assistant.
    @Test func aDragIsAnsweredAtOnceAndItsEndWithTheOutcome() async throws {
        let lamp = try haID("light.lamp")
        await phone.subscribe(.all)
        fixture.holdCalls()
        for percent in [30, 40, 60] {
            #expect(await result(.setBrightness(percent: percent, isFinal: false), "light.lamp") == .some(nil))
        }
        #expect(fixture.store.drafts[lamp] == .init(percent: 60, isDragging: true))
        await eventually { fixture.calls.isEmpty == false }
        #expect(fixture.calls == ["light.lamp turn_on 77"], "Throttled as on the Mac")

        let end = phone.send(.setBrightness(percent: 70, isFinal: true), to: "light.lamp")
        await drainMainActor()
        #expect(fixture.store.drafts[lamp] == .init(percent: 70, isDragging: false))
        #expect(phone.results.count == 3)
        fixture.finishCall()
        await eventually { fixture.calls.count == 2 }
        #expect(phone.results.count == 3)
        fixture.finishCall(.unconfirmed)
        await eventually { phone.results.count == 4 }
        #expect(fixture.calls.last == "light.lamp turn_on 179")
        #expect(phone.results.last == .init(requestID: end, failure: .unconfirmed))
    }

    @Test func theEndOfADragIsNotSentTwice() async {
        await phone.subscribe(.all)
        #expect(await result(.setBrightness(percent: 30, isFinal: false), "light.lamp") == .some(nil))
        await eventually { fixture.calls.count == 1 && fixture.store.inFlight.isEmpty }
        #expect(await result(.setBrightness(percent: 30, isFinal: true), "light.lamp") == .some(nil))
        await drainMainActor()
        #expect(fixture.calls == ["light.lamp turn_on 77"])
    }

    /// Also after the pause of the drag, when a repeated value would be sent again.
    @Test func theReleasedValueOfADragIsNotReportedAgain() async {
        await phone.subscribe(.all)
        #expect(await result(.setBrightness(percent: 30, isFinal: false), "light.lamp") == .some(nil))
        await eventually { fixture.calls.count == 1 && fixture.store.inFlight.isEmpty }
        await drainMainActor()
        await fixture.sessionClock.advance(by: .milliseconds(150))
        await drainMainActor()
        #expect(await result(.setBrightness(percent: 30, isFinal: true), "light.lamp") == .some(nil))
        await drainMainActor()
        #expect(fixture.calls == ["light.lamp turn_on 77"])
    }

    /// A lamp with a transition reports the values it passes through. No phone may see its slider jump back.
    @Test func neitherPhoneSeesTheValuesInBetween() async throws {
        let other = RemoteHomeAssistantPhone(fixture.provider)
        await phone.subscribe(.all)
        await other.subscribe(.all)
        await eventually { phone.snapshots.count == 1 && other.snapshots.count == 1 }
        #expect(await result(.setBrightness(percent: 90, isFinal: true), "light.lamp") == .some(nil))
        for raw in [140, 180, 200] {
            fixture.change(try haEntity("light.lamp", state: .on, raw: raw))
            await fixture.passIdleTime()
        }
        fixture.change(try haEntity("light.lamp", state: .on, raw: 230))
        await fixture.pass(until: { fixture.store.drafts.isEmpty })
        await fixture.passIdleTime()
        for snapshots in [phone.snapshots, other.snapshots] {
            #expect(snapshots.map { $0.entities.first { $0.id == "light.lamp" }?.brightness } == [50, 90])
        }
    }

    /// The last one to move the slider wins, for the Mac and both phones alike.
    @Test func twoControllersShareOneDraft() async throws {
        let other = RemoteHomeAssistantPhone(fixture.provider)
        await phone.subscribe(.all)
        await other.subscribe(.all)
        #expect(await result(.setBrightness(percent: 20, isFinal: false), "light.lamp") == .some(nil))
        await fixture.pass(until: { other.shown("light.lamp")?.brightness == 20 })
        other.send(.setBrightness(percent: 80, isFinal: false), to: "light.lamp")
        await fixture.pass(until: { phone.shown("light.lamp")?.brightness == 80 })
        fixture.store.send(.brightnessChanged(try haID("light.lamp"), 65))
        await fixture.pass(until: {
            phone.shown("light.lamp")?.brightness == 65 && other.shown("light.lamp")?.brightness == 65
        })
    }

    /// The end of the drag is lost with the connection of the phone.
    @Test func aDragWithoutAnEndReleasesItself() async throws {
        await phone.subscribe(.all)
        #expect(await result(.setBrightness(percent: 30, isFinal: false), "light.lamp") == .some(nil))
        fixture.provider.unsubscribe(peerID: phone.id)
        #expect(fixture.store.drafts.count == 1)
        for _ in 0..<5 {
            await drainMainActor()
            await fixture.sessionClock.advance(by: .seconds(1))
        }
        await eventually { fixture.store.drafts.isEmpty }
    }
}
