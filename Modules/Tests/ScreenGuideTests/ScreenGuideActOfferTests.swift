import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

/// How an ordinary question leads to a run, and how the panel ends one.
@MainActor
struct ScreenGuideActOfferTests {
    private nonisolated static let reply = #"{"answer":"I can do that.","act":true}"#

    private func makeStore(
        clock: any Clock<Duration> = TestClock(), act: ScreenGuideActFeature.State? = nil,
        _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<ScreenGuideFeature> {
        var state = ScreenGuideFeature.State()
        state.context = ActFixture.context
        state.question = " Make a note "
        state.act = act
        if act != nil { state.phase = .answered("I can do that.") }
        let store = TestStore(initialState: state) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideModel.stream = answering { _ in Self.reply }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { true }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.actsWithoutConfirming = { false }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.frontContext = { nil }
            $0.screenGuideScreen.hasAccessibility = { true }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: ActFixture.frame) }
            $0.screenGuideScreen.windowFrame = { _ in ActFixture.frame }
            $0.screenGuideAct.isAvailable = { _ in true }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideSpeaker.speak = { _ in Issue.record("Only the summary of a run is spoken") }
            $0.screenGuideSpeaker.read = { _, sentences in for await _ in sentences { Issue.record("An offer is not read aloud") } }
            configure(&$0)
        }
        store.exhaustivity = .off
        return store
    }

    private func running() -> ScreenGuideActFeature.State {
        var state = ScreenGuideActFeature.State(context: ActFixture.context, goal: "Make a note")
        state.run = UUID(0)
        state.stage = .looking
        return state
    }

    @Test func theOfferQuotesTheUserAndWaits() async {
        let clock = TestClock()
        let store = makeStore(clock: clock) {
            $0.screenGuideModel.stream = answering { request in
                #expect(request.systemInstructions.contains(#""act": true"#))
                return Self.reply
            }
        }
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        #expect(store.state.act?.goal == "Make a note" && store.state.act?.stage == .offered)
        await store.receive(\.act.appeared)
        // Return in the question field, and a click that is too early.
        await store.send(.submitTapped)
        await store.send(.act(.startTapped))
        #expect(store.state.act?.stage == .offered)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.act.armed)
        #expect(store.state.act?.isArmed == true)
        await store.send(.act(.declineTapped))
        #expect(store.state.act == nil)
    }

    /// The note must be true for the app it is shown for.
    @Test(arguments: [
        ("com.apple.Notes", true, false, true), ("com.apple.Notes", false, false, false), ("com.apple.Notes", true, true, false),
        // Its steps ask anyway, so they do not keep a run from starting by itself.
        ("com.apple.Safari", true, false, true), (nil, true, false, true),
    ] as [(String?, Bool, Bool, Bool)])
    func theOfferSaysWhetherStepsAsk(bundleID: String?, isOn: Bool, isVoiceOverOn: Bool, isUnattended: Bool) async {
        var context = ActFixture.context
        context.bundleID = bundleID
        let store = makeStore {
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.actsWithoutConfirming = { isOn }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuideSpeaker.isVoiceOverOn = { isVoiceOverOn }
        }
        await store.send(.dismissTapped)
        await store.send(.invoked(context))
        await store.send(.binding(.set(\.question, "Make a note")))
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        #expect(store.state.act?.isUnattended == isUnattended)
        #expect(store.state.act.map(ScreenGuideActReport.offerNoteKey)
            == (isUnattended ? "Screen Guide Act Unattended Offer Note" : "Screen Guide Act Offer Note"))
        await store.skipInFlightEffects(strict: false)
    }

    @Test(arguments: ["off", "denied", "no access"])
    func otherwiseNothingChangesForQuestions(reason: String) async {
        let store = makeStore {
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsAct = { reason != "off" }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuideScreen.hasAccessibility = { reason != "no access" }
            $0.screenGuideAct.isAvailable = { _ in reason != "denied" }
            $0.screenGuideModel.stream = answering { request in
                #expect(request.systemInstructions == ScreenGuidePrompt.systemInstructions(canTeach: true))
                return Self.reply
            }
        }
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        #expect(store.state.act == nil && store.state.phase == .answered("I can do that."))
    }

    @Test func theFirstDismissalStopsAndReportsTheSecondCloses() async {
        let stops = LockIsolated(0)
        let store = makeStore(act: running()) { $0.screenGuideAct.stop = { _ in stops.withValue { $0 += 1 } } }
        await store.send(.askAgainTapped)
        #expect(store.state.act?.isRunning == true)
        await store.send(.dismissTapped)
        await store.receive(\.act.stopTapped)
        #expect(store.state.act?.stage == .finished(.stopped) && stops.value == 1)
        await store.send(.dismissTapped)
        #expect(store.state == ScreenGuideFeature.State())
    }

    @Test func lockingTheMacStopsARun() async {
        let store = makeStore(act: running()) { $0.screenGuideAct.stop = { _ in } }
        await store.send(.voice(.interrupted))
        await store.receive(\.act.stopTapped)
        #expect(store.state.act?.stage == .finished(.stopped))
    }

    @Test func switchChangesWinOverARun() async throws {
        let reply = try ScreenGuideReplyParser.parse(#"{"answer":"A","act":"yes"}"#)
        #expect(!reply.offersAct)
        let store = makeStore {
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { true }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuideSwitches.offered = { [ScreenGuideSwitch(id: "darkMode", modelName: "Dark Mode", title: "Dark Mode")] }
            $0.screenGuideModel.stream = answering { _ in #"{"answer":"A","act":true,"actions":[{"id":"darkMode","on":true}]}"# }
        }
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        #expect(store.state.act == nil && store.state.plan != nil)
        await store.skipInFlightEffects(strict: false)
    }
}
