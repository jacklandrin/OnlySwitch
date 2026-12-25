import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteSkywalkFeatureTests {
    private typealias Feature = RemoteSkywalkFeature
    private typealias Content = RemoteSkywalkVoiceMessage.Content
    private typealias SkywalkStore = TestStoreOf<RemoteSkywalkFeature>
    private nonisolated static let first = Data([1, 0]), second = Data([2, 0])

    /// The two ways to turn the button on.
    enum Wish: CaseIterable {
        case toggle, guide
        var action: RemoteSkywalkFeature.Action { self == .toggle ? .toggleChanged(true) : .guideTurnOnTapped }
    }
    /// The two ways to press it.
    enum Touch: CaseIterable {
        case finger, accessibility
        var action: RemoteSkywalkFeature.Action { self == .finger ? .pressed : .accessibilityActivated }
    }

    private let phone = SkywalkPhone()
    /// How often the paywall was asked for.
    private let paywalls = LockIsolated(0)

    private func makeStore(
        access: RemoteSkywalkFeature.Access = .plus, showsButton: Bool = true, change: (inout RemoteSkywalkFeature.State) -> Void = { _ in }
    ) -> SkywalkStore {
        let defaults = UserDefaults.skywalkTest()
        let state = withDependencies { $0.defaultAppStorage = defaults } operation: {
            var state = Feature.State()
            state.access = access
            state.$showsButton.withLock { $0 = showsButton }
            change(&state)
            return state
        }
        let paywalls = paywalls
        let store: SkywalkStore = TestStore(initialState: state) {
            // `TestStore`'s closure is not a reducer builder.
            CombineReducers {
                RemoteSkywalkFeature()
                Reduce<RemoteSkywalkFeature.State, RemoteSkywalkFeature.Action> { _, action in
                    if action == .delegate(.plusRequired) { paywalls.withValue { $0 += 1 } }
                    return .none
                }
            }
        } withDependencies: {
            $0.defaultAppStorage = defaults
            phone.install(in: &$0)
        }
        store.exhaustivity = .off
        return store
    }

    private func press(_ store: SkywalkStore) async {
        let count = phone.contents.count
        await store.send(.pressed)
        await store.until("the beginning") { phone.contents.count == count + 1 }
        #expect(phone.contents.last == .begin && store.state.phase == .listening)
        await store.settleSkywalk()
    }

    /// Pressed, held for long enough, and heard.
    private func hold(_ store: SkywalkStore) async {
        await press(store)
        phone.hears(Self.first)
        await store.until("the audio") { phone.contents.last == .audio(Self.first) }
        await pass(Feature.minimumHold, store)
        #expect(store.state.isHeldLongEnough)
    }

    /// Held, released, and everything sent.
    private func speak(_ store: SkywalkStore) async {
        await hold(store)
        await store.send(.released)
        await pass(Feature.tail, store)
        await store.until("the end") { phone.contents.last == .end }
    }

    private func pass(_ duration: Duration, _ store: SkywalkStore) async {
        await store.settleSkywalk()
        await phone.clock.advance(by: duration)
        await store.settleSkywalk()
    }

    private func macSays(_ state: RemoteSkywalkVoiceState, _ store: SkywalkStore) async throws {
        let id = try #require(phone.sent.value.last?.utteranceID)
        await store.send(.statusReceived(.init(utteranceID: id, state: state)))
    }

    private func close(_ store: SkywalkStore) async {
        await store.skipReceivedActions(strict: false)
        await store.skipInFlightEffects(strict: false)
    }

    // MARK: Turning on

    @Test func offByDefault() {
        let state = withDependencies { $0.defaultAppStorage = .skywalkTest() } operation: { Feature.State() }
        #expect(state.showsButton == false && state.isButtonShown == false && state.didSeeGuide == false)
    }

    @Test(arguments: Wish.allCases)
    func turningOnWithPlusAsksForTheMicrophone(wish: Wish) async {
        let store = makeStore(showsButton: false)
        await store.send(wish.action)
        await store.until("the button") { store.state.isButtonShown }
        #expect(phone.permissionRequests.value == 1 && store.state.didSeeGuide && store.state.alert == nil)
        #expect(phone.recordings.value.isEmpty && phone.sent.value.isEmpty && paywalls.value == 0)
        await close(store)
    }

    /// The wish is kept, so allowing it later is enough.
    @Test func deniedPermissionShowsTheWayToSettings() async {
        phone.grants.setValue(false)
        let store = makeStore(showsButton: false)
        await store.send(.toggleChanged(true))
        await store.until("the alert") { store.state.alert != nil }
        #expect(store.state.isButtonShown)
        await store.send(.alert(.presented(.openSettingsTapped)))
        await store.until("Settings") { phone.settingsOpened.value == 1 }
        #expect(store.state.alert == nil && phone.recordings.value.isEmpty)
        await close(store)
    }

    @Test(arguments: Wish.allCases)
    func turningOnWithoutPlusShowsThePaywall(wish: Wish) async {
        let store = makeStore(access: .free, showsButton: false)
        await store.send(wish.action)
        await store.until("the paywall") { paywalls.value == 1 }
        await store.settleSkywalk()
        #expect(store.state.showsButton == false && phone.permissionRequests.value == 0)
        #expect(phone.recordings.value.isEmpty && phone.sent.value.isEmpty)
        await close(store)
    }

    /// The system prompt cannot appear over the paywall.
    @Test(arguments: Wish.allCases)
    func purchaseFinishesTurningOn(wish: Wish) async {
        let store = makeStore(access: .free, showsButton: false)
        await store.send(wish.action)
        await store.send(.accessChanged(.plus))
        await store.settleSkywalk()
        #expect(phone.permissionRequests.value == 0 && store.state.showsButton == false)
        await store.send(.paywallDidDismiss)
        await store.until("the button") { store.state.isButtonShown }
        #expect(phone.permissionRequests.value == 1 && paywalls.value == 1 && store.state.pendingEnable == nil)
        await close(store)
    }

    @Test func dismissingWithoutBuyingForgetsTheWish() async {
        let store = makeStore(access: .free, showsButton: false)
        await store.send(.toggleChanged(true))
        await store.send(.paywallDidDismiss)
        #expect(store.state.pendingEnable == nil)
        // Bought later, for something else.
        await store.send(.accessChanged(.plus))
        await store.send(.paywallDidDismiss)
        await store.settleSkywalk()
        #expect(store.state.showsButton == false && phone.permissionRequests.value == 0 && paywalls.value == 1)
        await close(store)
    }

    @Test(arguments: Wish.allCases, [true, false])
    func unresolvedAccessWaits(wish: Wish, becomesPlus: Bool) async {
        let store = makeStore(access: .unresolved, showsButton: false)
        await store.send(wish.action)
        await store.settleSkywalk()
        #expect(paywalls.value == 0 && phone.permissionRequests.value == 0 && store.state.showsButton == false)
        await store.send(.accessChanged(becomesPlus ? .plus : .free))
        if becomesPlus {
            await store.until("the button") { store.state.isButtonShown }
            #expect(phone.permissionRequests.value == 1 && paywalls.value == 0)
        } else {
            await store.until("the paywall") { paywalls.value == 1 }
            #expect(phone.permissionRequests.value == 0 && store.state.showsButton == false)
            // The wish goes on to wait for the paywall.
            await store.send(.accessChanged(.plus))
            await store.send(.paywallDidDismiss)
            await store.until("the button") { store.state.isButtonShown }
        }
        await close(store)
    }

    @Test func turningOffWhileWaitingForgetsTheWish() async {
        let store = makeStore(access: .unresolved, showsButton: false)
        await store.send(.toggleChanged(true))
        await store.send(.toggleChanged(false))
        await store.send(.accessChanged(.plus))
        await store.settleSkywalk()
        #expect(store.state.showsButton == false && phone.permissionRequests.value == 0)
        await close(store)
    }

    @Test func anotherPaywallTurnsNothingOn() async {
        let store = makeStore(showsButton: false)
        await store.send(.paywallDidDismiss)
        await store.settleSkywalk()
        #expect(store.state.showsButton == false && phone.permissionRequests.value == 0)
        await close(store)
    }

    @Test func turningOffWhileRecordingCancels() async {
        let store = makeStore()
        await hold(store)
        await store.send(.toggleChanged(false))
        await store.until("the cancellation") { phone.contents.last == .cancel }
        #expect(store.state.showsButton == false && store.state.phase == .idle)
        await close(store)
    }

    @Test func dismissingTheGuideIsRemembered() async {
        let store = makeStore(showsButton: false)
        await store.send(.guideDismissed)
        #expect(store.state.didSeeGuide && store.state.showsButton == false && phone.permissionRequests.value == 0)
        // The next launch.
        let defaults = store.dependencies.defaultAppStorage
        let relaunched = withDependencies { $0.defaultAppStorage = defaults } operation: { Feature.State() }
        #expect(relaunched.didSeeGuide)
        await close(store)
    }

    @Test(arguments: [RemoteSkywalkFeature.Access.unresolved, .free, .plus])
    func reviewDemoNeverTurnsOn(access: RemoteSkywalkFeature.Access) async {
        // The preference is shared with the real app.
        for showsButton in [true, false] {
            let store = makeStore(access: access, showsButton: showsButton) { $0.isAvailable = false }
            for action in [Feature.Action.toggleChanged(true), .guideTurnOnTapped, .pressed, .accessibilityActivated] {
                await store.send(action)
                await store.settleSkywalk()
            }
            #expect(store.state.isButtonShown == false && store.state.showsButton == showsButton && store.state.phase == .idle)
            #expect(phone.permissionRequests.value == 0 && phone.recordings.value.isEmpty && phone.sent.value.isEmpty && paywalls.value == 0)
            await close(store)
        }
    }

    // MARK: Speaking

    @Test func holdingSendsBeginAudioEnd() async throws {
        let store = makeStore()
        await press(store)
        #expect(store.state.isRecording == false)
        phone.hears(Self.first)
        await store.until("the recording") { store.state.isRecording }
        phone.hears(Self.second)
        await store.until("the audio") { phone.contents.count == 3 }
        await pass(Feature.minimumHold, store)
        await store.send(.released)
        #expect(store.state.phase == .transcribing && store.state.isRecording == false)
        // The last word is still being spoken.
        await pass(Feature.tail - .milliseconds(1), store)
        #expect(phone.finishes.value == 0)
        phone.hears(Self.first)
        await pass(.milliseconds(1), store)
        await store.until("the end") { phone.contents.last == .end }
        #expect(phone.contents == [.begin, .audio(Self.first), .audio(Self.second), .audio(Self.first), .end])
        #expect(Set(phone.sent.value.map(\.utteranceID)).count == 1 && phone.finishes.value == 1 && phone.recordings.value.count == 1)
        try await macSays(.transcribing, store)
        #expect(store.state.phase == .transcribing)
        try await macSays(.finished, store)
        #expect(store.state.phase == .idle && store.state.notice == nil)
        await pass(.seconds(60), store)
        #expect(store.state.notice == nil && phone.contents.count == 5)
        await close(store)
    }

    @Test(arguments: Touch.allCases)
    func pressWithoutPlusShowsOnlyThePaywall(touch: Touch) async {
        phone.permission.setValue(.undetermined)
        let store = makeStore(access: .free)
        await store.send(touch.action)
        await store.until("the paywall") { paywalls.value == 1 }
        await store.send(.released)
        await store.settleSkywalk()
        #expect(phone.recordings.value.isEmpty && phone.sent.value.isEmpty && phone.permissionRequests.value == 0)
        #expect(store.state.showsButton && store.state.phase == .idle)
        await close(store)
    }

    /// A subscriber must not see a paywall because StoreKit has not answered yet.
    @Test(arguments: Touch.allCases)
    func pressWhileUnresolvedExplains(touch: Touch) async {
        let store = makeStore(access: .unresolved)
        await store.send(touch.action)
        await store.settleSkywalk()
        #expect(store.state.notice == .checkingPlus && store.state.phase == .idle && paywalls.value == 0)
        #expect(phone.recordings.value.isEmpty && phone.sent.value.isEmpty)
        await store.send(.accessChanged(.plus))
        await press(store)
        #expect(store.state.notice == nil)
        await close(store)
    }

    @Test func lapseDuringAHoldCancels() async {
        let store = makeStore()
        await hold(store)
        await store.send(.accessChanged(.free))
        await store.until("the cancellation") { phone.contents.last == .cancel }
        await store.send(.released)
        await pass(.seconds(1), store)
        #expect(store.state.phase == .idle && store.state.showsButton && phone.contents.contains(.end) == false)
        await store.until("silence") { phone.dropped.value == 1 }
        await close(store)
    }

    @Test func lapseWhileTranscribingLetsItFinish() async throws {
        let store = makeStore()
        await hold(store)
        await store.send(.released)
        await store.send(.accessChanged(.free))
        #expect(store.state.phase == .transcribing)
        await pass(Feature.tail, store)
        await store.until("the end") { phone.contents.last == .end }
        try await macSays(.finished, store)
        #expect(store.state.phase == .idle)
        await close(store)
    }

    @Test(arguments: Touch.allCases)
    func revokedPermissionShowsTheAlert(touch: Touch) async {
        phone.permission.setValue(.denied)
        let store = makeStore()
        await store.send(touch.action)
        await store.settleSkywalk()
        #expect(store.state.alert != nil && store.state.phase == .idle)
        #expect(phone.recordings.value.isEmpty && phone.sent.value.isEmpty && phone.permissionRequests.value == 0)
        await close(store)
    }

    /// Restored to a new phone. The prompt ends the touch.
    @Test func undeterminedPermissionAsks() async {
        phone.permission.setValue(.undetermined)
        let store = makeStore()
        await store.send(.pressed)
        await store.until("the prompt") { phone.permissionRequests.value == 1 }
        await store.settleSkywalk()
        #expect(store.state.phase == .idle && phone.recordings.value.isEmpty && phone.sent.value.isEmpty)
        await close(store)
    }

    // MARK: Taking it back

    @Test func aSlipIsCancelled() async {
        let store = makeStore()
        await press(store)
        await pass(.milliseconds(200), store)
        await store.send(.released)
        #expect(store.state.phase == .idle && store.state.notice == .tooShort)
        await store.until("the cancellation") { phone.contents == [.begin, .cancel] }
        await store.until("silence") { phone.dropped.value == 1 }
        await pass(Feature.noticeDuration, store)
        #expect(store.state.notice == nil && phone.contents == [.begin, .cancel])
        await close(store)
    }

    @Test func slidingAwayCancels() async {
        let store = makeStore()
        await hold(store)
        await store.send(.slidAway(true))
        #expect(store.state.isCancelArmed && store.state.phase == .listening)
        await store.send(.released)
        await store.until("the cancellation") { phone.contents == [.begin, .audio(Self.first), .cancel] }
        await pass(.seconds(1), store)
        #expect(store.state.phase == .idle && store.state.notice == nil && store.state.isCancelArmed == false)
        #expect(phone.contents.last == .cancel)
        await close(store)
    }

    @Test func slidingBackSends() async {
        let store = makeStore()
        await hold(store)
        await store.send(.slidAway(true))
        await store.send(.slidAway(false))
        await store.send(.released)
        await pass(Feature.tail, store)
        await store.until("the end") { phone.contents == [.begin, .audio(Self.first), .end] }
        await close(store)
    }

    /// The gesture was taken away, or something covers the button.
    @Test func aLostGestureCancelsOnlyWhileHolding() async {
        let store = makeStore()
        await store.send(.cancelled)
        await store.settleSkywalk()
        #expect(phone.sent.value.isEmpty)
        await speak(store)
        await store.send(.cancelled)
        await store.settleSkywalk()
        #expect(store.state.phase == .transcribing && phone.contents.last == .end)
        await hold(store)
        await store.send(.cancelled)
        await store.until("the cancellation") { phone.contents.last == .cancel }
        #expect(store.state.phase == .idle && store.state.notice == nil)
        await close(store)
    }

    @Test func theLimitEndsTheUtterance() async {
        let store = makeStore()
        await hold(store)
        await pass(.seconds(RemoteSkywalkVoiceLimits.maximumSeconds) - Feature.minimumHold, store)
        #expect(store.state.phase == .transcribing)
        await pass(Feature.tail, store)
        await store.until("the end") { phone.contents.last == .end }
        // The finger is still down.
        await store.send(.released)
        await store.settleSkywalk()
        #expect(store.state.phase == .transcribing && phone.contents == [.begin, .audio(Self.first), .end])
        await close(store)
    }

    /// Without holding, a short recording is no slip.
    @Test func accessibilityStartsAndStops() async {
        let store = makeStore()
        await store.send(.accessibilityActivated)
        await store.until("the beginning") { phone.contents == [.begin] }
        await store.send(.accessibilityActivated)
        #expect(store.state.phase == .transcribing)
        await pass(Feature.tail, store)
        await store.until("the end") { phone.contents == [.begin, .end] }
        await close(store)
    }

    // MARK: Failures

    @Test func microphoneFailureTellsTheMac() async {
        let store = makeStore()
        await hold(store)
        phone.recordings.value.last?.finish(throwing: RemoteMicrophoneError.interrupted)
        await store.until("the notice") { store.state.notice == .failed }
        #expect(phone.contents == [.begin, .audio(Self.first), .cancel] && store.state.phase == .idle)
        await close(store)
    }

    @Test(arguments: [
        (RemoteProtocolError.Code.upgradeRequired, RemoteSkywalkNotice.updateMac), (.actionNotSupported, .updateMac),
        (.authenticationFailed, .offline), (.invalidFrame, .failed),
    ])
    func sendErrorsBecomeNotices(code: RemoteProtocolError.Code, notice: RemoteSkywalkNotice) async {
        phone.sendError.setValue(RemoteProtocolError(code: code, message: ""))
        let store = makeStore()
        await store.send(.pressed)
        phone.hears(Self.first)
        await store.until("the notice") { store.state.notice == notice }
        await store.until("silence") { phone.dropped.value == 1 }
        #expect(store.state.phase == .idle && phone.sent.value.isEmpty)
        await close(store)
    }

    /// Nothing said before the connection answers is lost, and the recording does not go on for ever.
    @Test func aReleaseBeforeBeginIsSentStillEnds() async {
        let network = SkywalkGate()
        phone.network.setValue(network)
        let store = makeStore()
        await store.send(.pressed)
        await store.until("the microphone") { phone.recordings.value.count == 1 }
        phone.hears(Self.first)
        await pass(.milliseconds(400), store)
        await store.send(.released)
        await pass(Feature.tail, store)
        await store.until("the end of the recording") { phone.finishes.value == 1 }
        #expect(phone.sent.value.isEmpty)
        network.open()
        await store.until("the whole utterance") { phone.contents == [.begin, .audio(Self.first), .end] }
        await close(store)
    }

    @Test(arguments: [
        (RemoteSkywalkVoiceFailure.unsupported, RemoteSkywalkNotice.unsupportedMac), (.notReady, .notReady), (.busy, .busy), (.locked, .locked),
        (.noSpeech, .noSpeech), (.interrupted, .interrupted), (.failed, .failed),
    ])
    func everyFailureOfTheMacIsShown(failure: RemoteSkywalkVoiceFailure, notice: RemoteSkywalkNotice) async throws {
        let store = makeStore()
        await hold(store)
        try await macSays(.failed(failure), store)
        #expect(store.state.phase == .idle && store.state.notice == notice)
        await store.until("silence") { phone.dropped.value == 1 }
        // The Mac has already forgotten it.
        await store.send(.released)
        await pass(.seconds(1), store)
        #expect(phone.contents == [.begin, .audio(Self.first)])
        await close(store)
    }

    @Test func statusesOfOtherUtterancesAreIgnored() async {
        let store = makeStore()
        await hold(store)
        for state in [RemoteSkywalkVoiceState.transcribing, .finished, .failed(.busy)] {
            await store.send(.statusReceived(.init(utteranceID: UUID(99), state: state)))
        }
        #expect(store.state.phase == .listening && store.state.notice == nil)
        await close(store)
    }

    /// A session that has just closed throws a cancellation that nobody asked for.
    @Test func aClosedSessionEndsTheRecording() async {
        let store = makeStore()
        await hold(store)
        phone.sendError.setValue(CancellationError())
        phone.hears(Self.first)
        await store.until("silence") { phone.dropped.value == 1 }
        await store.until("the notice") { store.state.notice == .offline }
        #expect(store.state.phase == .idle)
        await close(store)
    }

    @Test func theMacsLimitStopsTheMicrophone() async throws {
        let store = makeStore()
        await hold(store)
        await store.send(.slidAway(true))
        try await macSays(.transcribing, store)
        #expect(store.state.phase == .transcribing && !store.state.isRecording && !store.state.isCancelArmed)
        await store.until("silence") { phone.dropped.value == 1 }
        await store.send(.released)
        try await macSays(.finished, store)
        #expect(store.state.phase == .idle && store.state.notice == nil && phone.contents == [.begin, .audio(Self.first)])
        await close(store)
    }

    @Test func noAnswerTimesOut() async {
        let store = makeStore()
        await speak(store)
        await pass(Feature.responseTimeout - Feature.tail - .milliseconds(1), store)
        #expect(store.state.phase == .transcribing)
        await pass(.milliseconds(1), store)
        #expect(store.state.phase == .idle && store.state.notice == .failed)
        await close(store)
    }

    // MARK: The Mac or the app goes away

    /// A half sentence is not completed after the connection is back.
    @Test(arguments: [true, false])
    func connectionLostStopsEverything(isReleased: Bool) async {
        let store = makeStore()
        await hold(store)
        if isReleased { await store.send(.released) }
        await store.send(.connectionLost)
        #expect(store.state.phase == .idle && store.state.notice == .offline)
        await store.until("silence") { phone.dropped.value == 1 }
        await store.send(.released)
        await pass(.seconds(1), store)
        #expect(phone.contents == [.begin, .audio(Self.first)])
        await close(store)
    }

    @Test func connectionLostWithoutARecordingSaysNothing() async {
        let store = makeStore()
        await store.send(.connectionLost)
        #expect(store.state.notice == nil)
        await close(store)
    }

    @Test func leavingTheAppCancelsAHold() async {
        let store = makeStore()
        await hold(store)
        await store.send(.leftForeground)
        await store.until("the cancellation") { phone.contents.last == .cancel }
        await store.until("silence") { phone.dropped.value == 1 }
        #expect(store.state.phase == .idle && store.state.notice == nil)
        await close(store)
    }

    /// The last words are still on their way. When the connection closes first, there is nothing to complain about.
    @Test(arguments: [true, false])
    func leavingTheAppAfterSpeakingStillSendsTheEnd(isConnected: Bool) async {
        let store = makeStore()
        await hold(store)
        await store.send(.released)
        await store.send(.leftForeground)
        if !isConnected { phone.sendError.setValue(RemoteProtocolError(code: .authenticationFailed, message: "")) }
        await pass(Feature.tail, store)
        await store.until("the end of the recording") { phone.finishes.value == 1 }
        if isConnected { await store.until("the end") { phone.contents.last == .end } }
        await pass(Feature.responseTimeout, store)
        #expect(store.state.phase == .idle && store.state.notice == nil && phone.contents.contains(.cancel) == false)
        await close(store)
    }

    @Test func aSecondPressWhileTranscribingStartsAnew() async throws {
        let store = makeStore()
        await speak(store)
        let old = try #require(phone.sent.value.last?.utteranceID)
        await press(store)
        let new = try #require(phone.sent.value.last?.utteranceID)
        #expect(new != old && phone.recordings.value.count == 2)
        await store.send(.statusReceived(.init(utteranceID: old, state: .failed(.interrupted))))
        #expect(store.state.phase == .listening && store.state.notice == nil)
        // The time limit of the old answer is over, too.
        phone.hears(Self.second)
        await pass(Feature.responseTimeout, store)
        #expect(store.state.phase == .listening && store.state.utteranceID == new)
        await close(store)
    }
}
