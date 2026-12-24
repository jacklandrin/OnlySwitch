import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

@MainActor
struct ScreenGuidePlanTests {
    private nonisolated static let context = ScreenGuideContext(pid: 42, appName: "Notes", windowID: 7, displayID: 1)
    private nonisolated static let offered = [
        ScreenGuideSwitch(id: "darkMode", modelName: "Dark Mode", title: "Dark Mode"),
        ScreenGuideSwitch(id: "keepAwake", modelName: "Keep Awake", title: "Keep Awake"),
    ]
    private nonisolated static let reply = #"{"answer":"I can do that.","target":{"label":"OK","confidence":"high","box":{"x":0.5,"y":0.5,"width":0.1,"height":0.1}},"actions":[{"id":"darkMode","on":true},{"id":"keepAwake","on":true}]}"#
    private nonisolated static let actions = [
        ScreenGuideAction(switchID: "darkMode", title: "Dark Mode", isOn: true),
        ScreenGuideAction(switchID: "keepAwake", title: "Keep Awake", isOn: true),
    ]

    private func makeStore(
        clock: TestClock<Duration>, plan: ScreenGuideActionPlan? = nil,
        _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<ScreenGuideFeature> {
        var state = ScreenGuideFeature.State()
        state.context = Self.context
        state.question = "Dark mode and stay awake"
        if let plan { state.plan = plan; state.phase = .answered("I can do that.") }
        return TestStore(initialState: state) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideModel.stream = answering { _ in Self.reply }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { true }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { false }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.frontContext = { nil }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: .zero) }
            $0.screenGuideScreen.windowFrame = { _ in .zero }
            $0.screenGuideSwitches.offered = { Self.offered }
            configure(&$0)
        }
    }

    private static func armed() -> ScreenGuideActionPlan {
        var plan = ScreenGuideActionPlan(actions)
        plan.isArmed = true
        return plan
    }

    @Test func actionsWaitForAConfirmationThatIsNotTooFast() async {
        let clock = TestClock()
        let performed = LockIsolated<[String]>([])
        let store = makeStore(clock: clock) {
            $0.screenGuideModel.stream = answering { request in
                #expect(request.systemInstructions.contains("keepAwake: Keep Awake"))
                return Self.reply
            }
            $0.screenGuideSwitches.perform = { action in
                performed.withValue { $0.append(action.switchID) }
                return action.switchID == "darkMode" ? .failed : .changed
            }
        }
        await store.send(.submitTapped) { $0.phase = .thinking; $0.request += 1 }
        await store.receive(\.resolved) {
            $0.finish("I can do that.")
            $0.plan = ScreenGuideActionPlan(Self.actions)
        }
        await store.send(.plan(.confirmTapped))
        #expect(performed.value.isEmpty)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.plan.armed) { $0.plan?.isArmed = true }
        await store.send(.plan(.confirmTapped)) { $0.plan?.stage = .running }
        await store.receive(\.plan.performed) { $0.plan?.items[0].outcome = .failed }
        await store.receive(\.plan.performed) { $0.plan?.items[1].outcome = .changed }
        await store.receive(\.plan.completed) { $0.plan?.stage = .finished }
        #expect(performed.value == ["darkMode", "keepAwake"])
        await store.send(.plan(.confirmTapped))
    }

    @Test func returnFromTheQuestionFieldDoesNotConfirm() async {
        await makeStore(clock: TestClock(), plan: Self.armed()).send(.submitTapped)
    }

    @Test func declineChangesNothing() async {
        await makeStore(clock: TestClock(), plan: Self.armed()).send(.plan(.declineTapped)) { $0.plan = nil }
    }

    @Test func theSettingIsCheckedAgainAtConfirmation() async {
        let store = makeStore(clock: TestClock(), plan: Self.armed()) {
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { false }
            $0.screenGuidePreferences.actModel = { nil }
        }
        await store.send(.plan(.confirmTapped)) { $0.plan = nil }
    }

    @Test func withoutTheSettingNoNamesAreSentAndActionsAreIgnored() async {
        let store = makeStore(clock: TestClock()) {
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { false }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuideSwitches.offered = { Issue.record("Must not be read"); return [] }
            $0.screenGuideModel.stream = answering { request in
                #expect(!request.systemInstructions.contains("Dark Mode"))
                return #"{"answer":"OK","actions":[{"id":"darkMode","on":true}]}"#
            }
        }
        await store.send(.submitTapped) { $0.phase = .thinking; $0.request += 1 }
        await store.receive(\.resolved) { $0.finish("OK") }
        await store.send(.dismissTapped) { $0 = ScreenGuideFeature.State(); $0.request = 1 }
    }

    @Test func dismissingFinishesTheCurrentSwitchAndSkipsTheRest() async {
        let gate = AsyncStream.makeStream(of: Void.self)
        let performed = LockIsolated<[String]>([])
        let store = makeStore(clock: TestClock(), plan: Self.armed()) {
            $0.screenGuideSwitches.perform = { action in
                performed.withValue { $0.append(action.switchID) }
                // Like a script, this does not stop when cancelled.
                await Task { for await _ in gate.stream { break } }.value
                return .changed
            }
        }
        await store.send(.plan(.confirmTapped)) { $0.plan?.stage = .running }
        while performed.value.isEmpty { await Task.yield() }
        await store.send(.askAgainTapped)
        await store.send(.voice(.pressed(Self.context)))
        await store.send(.dismissTapped) { $0 = ScreenGuideFeature.State() }
        gate.continuation.yield()
        await store.finish()
        #expect(performed.value == ["darkMode"])
    }
}
