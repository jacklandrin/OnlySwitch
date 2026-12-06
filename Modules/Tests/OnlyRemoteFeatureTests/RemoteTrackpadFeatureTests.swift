import ComposableArchitecture
import CoreGraphics
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteTrackpadFeatureTests {
    private let macID = UUID(uuidString: "00000000-0000-0000-0000-000000000501")!
    private let otherMacID = UUID(uuidString: "00000000-0000-0000-0000-000000000502")!
    private let upgradeMessage = String(localized: "This Mac needs a newer OnlySwitch version to use Trackpad.")

    // MARK: Visibility and status

    @Test func visibleAndAuthenticatedRequestsStatusWithPrompt() async {
        let spy = TrackpadConnectionSpy()
        let store = makeStore(initialState: idleState(), spy: spy)

        await store.send(.visibilityChanged(true)) { $0.isVisible = true }
        await store.finish()
        #expect(await spy.statusPrompts == [true])

        // Becoming visible again while already visible does not re-request.
        await store.send(.visibilityChanged(true))
        await store.finish()
        #expect(await spy.statusPrompts == [true])
    }

    @Test func visibleWhileOfflineWaitsForAuthenticationThenRequestsWithoutPrompt() async {
        let spy = TrackpadConnectionSpy()
        var state = idleState()
        state.connectionState = .offline(nil)
        let store = makeStore(initialState: state, spy: spy)

        await store.send(.visibilityChanged(true)) { $0.isVisible = true }
        await store.finish()
        #expect(await spy.statusPrompts.isEmpty)

        await store.send(.connectionEvent(.authenticated(otherMacID)))
        await store.send(.connectionEvent(.authenticated(macID))) { $0.connectionState = .authenticated }
        await store.finish()
        #expect(await spy.statusPrompts == [false])
    }

    @Test func authenticationWhileHiddenDoesNotRequestStatus() async {
        let spy = TrackpadConnectionSpy()
        var state = idleState()
        state.connectionState = .connecting
        let store = makeStore(initialState: state, spy: spy)

        await store.send(.connectionEvent(.authenticated(macID))) { $0.connectionState = .authenticated }
        await store.finish()
        #expect(await spy.statusPrompts.isEmpty)
    }

    @Test(arguments: [RemoteProtocolError.Code.upgradeRequired, .actionNotSupported])
    func oldMacShowsUpgradeMessage(code: RemoteProtocolError.Code) async {
        let error = RemoteProtocolError(code: code, message: "Trackpad requires a newer OnlySwitch")
        let store = TestStore(initialState: idleState()) { RemoteTrackpadFeature() } withDependencies: {
            $0.continuousClock = TestClock()
            $0.remoteConnection.requestTrackpadStatus = { _ in throw error }
        }

        await store.send(.visibilityChanged(true)) { $0.isVisible = true }
        await store.receive(.statusRequestFailed(error)) { $0.availabilityMessage = upgradeMessage }
        #expect(store.state.canControl == false)
    }

    @Test func otherStatusFailuresDoNotShowUpgradeMessage() async {
        let store = TestStore(initialState: controllingState()) { RemoteTrackpadFeature() }
        await store.send(.statusRequestFailed(.init(code: .executionFailed, message: "Failed")))
    }

    @Test func statusEventsControlAccessAndCheckAgainPrompts() async {
        let spy = TrackpadConnectionSpy()
        var state = idleState()
        state.isVisible = true
        state.availabilityMessage = "Stale"
        let store = makeStore(initialState: state, spy: spy)

        await store.send(.connectionEvent(.trackpad(otherMacID, .init(accessibilityGranted: true))))
        await store.send(.connectionEvent(.trackpad(macID, .init(accessibilityGranted: false)))) {
            $0.status = .init(accessibilityGranted: false)
        }
        #expect(store.state.canControl == false)
        await store.send(.gestures([.tap(fingers: 1, count: 1)]))

        await store.send(.checkAgainTapped)
        await store.finish()
        #expect(await spy.statusPrompts == [true])

        await store.send(.connectionEvent(.trackpad(macID, .init(accessibilityGranted: true)))) {
            $0.status = .init(accessibilityGranted: true)
            $0.availabilityMessage = nil
        }
        #expect(store.state.canControl)
    }

    @Test func checkAgainIgnoredWhenInactive() async {
        let spy = TrackpadConnectionSpy()
        let store = makeStore(initialState: idleState(), spy: spy)
        await store.send(.checkAgainTapped)
        await store.finish()
        #expect(await spy.statusPrompts.isEmpty)
    }

    // MARK: Gating

    @Test func gesturesIgnoredUntilAccessibilityGranted() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        var state = controllingState()
        state.status = nil
        let store = makeStore(initialState: state, spy: spy, clock: clock)

        await store.send(.gestures([.pointer(dx: 1, dy: 1), .tap(fingers: 1, count: 1)]))
        await clock.advance(by: .milliseconds(100))
        #expect(await spy.batches.isEmpty)
    }

    @Test func noSendsWhenNotVisible() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        var state = controllingState()
        state.isVisible = false
        let store = makeStore(initialState: state, spy: spy, clock: clock)

        #expect(store.state.canControl == false)
        await store.send(.gestures([.pointer(dx: 1, dy: 1), .dragBegan]))
        await store.send(.flushTick)
        await clock.advance(by: .milliseconds(100))
        await store.finish()
        #expect(await spy.batches.isEmpty)
    }

    @Test func flushTickWithQueuedEventsDoesNothingOnceInactive() async {
        let spy = TrackpadConnectionSpy()
        var state = controllingState()
        state.connectionState = .offline(nil)
        state.queue.append(.move(dx: 1, dy: 0))
        state.isFlushScheduled = true
        let store = makeStore(initialState: state, spy: spy)

        await store.send(.flushTick) { $0.isFlushScheduled = false }
        await store.finish()
        #expect(await spy.batches.isEmpty)
    }

    // MARK: Batching

    @Test func pointerMovesCoalesceIntoOneBatch() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures([.pointer(dx: 1, dy: 2), .pointer(dx: 3, dy: 4)])) {
            $0.queue.append(.move(dx: 4, dy: 6))
            $0.isFlushScheduled = true
        }
        await store.send(.gestures([.pointer(dx: 0.5, dy: 0)])) {
            $0.queue.append(.move(dx: 0.5, dy: 0))
        }
        await clock.advance(by: .milliseconds(7))
        #expect(await spy.batches.isEmpty)
        await flush(store, clock, after: .milliseconds(1))
        #expect(await spy.batches == [[.move(dx: 4.5, dy: 6)]])
    }

    @Test func onlyOneBatchInFlight() async {
        let spy = TrackpadConnectionSpy()
        let gate = SendGate()
        let clock = TestClock()
        let store = TestStore(initialState: controllingState()) { RemoteTrackpadFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.remoteConnection.sendTrackpad = { events in
                await spy.recordBatch(events)
                await gate.wait()
            }
        }

        await store.send(.gestures([.pointer(dx: 1, dy: 0)])) {
            $0.queue.append(.move(dx: 1, dy: 0))
            $0.isFlushScheduled = true
        }
        await clock.advance(by: RemoteTrackpadFeature.flushInterval)
        await store.receive(.flushTick) {
            $0.isFlushScheduled = false
            $0.queue.removeAll()
            $0.isSending = true
        }

        await store.send(.gestures([.tap(fingers: 1, count: 1)])) {
            $0.queue.append(.click(button: .left, count: 1))
            $0.isFlushScheduled = true
        }
        await clock.advance(by: RemoteTrackpadFeature.flushInterval)
        // The first batch is still in flight, so the click stays queued.
        await store.receive(.flushTick) { $0.isFlushScheduled = false }

        await gate.open()
        await store.receive(.sendFinished(nil)) { $0.isSending = false }
        await store.receive(.flushTick) {
            $0.queue.removeAll()
            $0.isSending = true
        }
        await store.receive(.sendFinished(nil)) { $0.isSending = false }
        #expect(await spy.batches == [[.move(dx: 1, dy: 0)], [.click(button: .left, count: 1)]])
    }

    @Test func discreteEventsKeepTheirOrder() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures([
            .pointer(dx: 1, dy: 0),
            .tap(fingers: 1, count: 1),
            .pointer(dx: 2, dy: 0),
            .tap(fingers: 1, count: 2),
            .tap(fingers: 2, count: 1),
            .tap(fingers: 3, count: 1),
        ])) {
            $0.queue.append(.move(dx: 1, dy: 0))
            $0.queue.append(.click(button: .left, count: 1))
            $0.queue.append(.move(dx: 2, dy: 0))
            $0.queue.append(.click(button: .left, count: 2))
            $0.queue.append(.click(button: .right, count: 1))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        #expect(await spy.batches == [[
            .move(dx: 1, dy: 0),
            .click(button: .left, count: 1),
            .move(dx: 2, dy: 0),
            .click(button: .left, count: 2),
            .click(button: .right, count: 1),
        ]])
    }

    @Test(arguments: [
        (RemoteTrackpadGesture.Direction.up, RemoteTrackpadSystemGesture.missionControl),
        (.down, .appExpose),
        (.left, .nextSpace),
        (.right, .previousSpace),
    ])
    func swipeDirectionsMapToSystemGestures(
        direction: RemoteTrackpadGesture.Direction,
        expected: RemoteTrackpadSystemGesture
    ) async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures([.swipe(fingers: 4, direction: direction)])) {
            $0.queue.append(.system(expected))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        #expect(await spy.batches == [[.system(expected)]])
    }

    @Test func systemGestureButtonSendsTheSystemEvent() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.systemGestureTapped(.missionControl)) {
            $0.queue.append(.system(.missionControl))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        #expect(await spy.batches == [[.system(.missionControl)]])
    }

    @Test func systemGestureButtonIsIgnoredWithoutAccessibility() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        var state = controllingState()
        state.status = .init(accessibilityGranted: false)
        let store = makeStore(initialState: state, spy: spy, clock: clock)

        await store.send(.systemGestureTapped(.nextSpace))
        await clock.advance(by: .milliseconds(50))
        #expect(await spy.batches.isEmpty)
    }

    // MARK: Gesture options and Plus gating

    @Test func withoutPlusOptionalGesturesAndButtonsAreDropped() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let state = isolatedControllingState(entitled: false)
        #expect(state.gestureOptions == .disabled)
        let store = makeStore(initialState: state, spy: spy, clock: clock)

        await store.send(.gestures([.pinch(step: 1), .swipe(fingers: 4, direction: .up)]))
        await store.send(.systemGestureTapped(.missionControl))
        await clock.advance(by: .milliseconds(50))
        #expect(await spy.batches.isEmpty)
    }

    @Test func turnedOffGesturesAreDroppedButOthersStillWork() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let state = isolatedControllingState(pinch: false, fourFinger: false)
        let store = makeStore(initialState: state, spy: spy, clock: clock)

        await store.send(.gestures([.pinch(step: 1), .swipe(fingers: 4, direction: .left), .tap(fingers: 2, count: 1)])) {
            $0.queue.append(.click(button: .right, count: 1))
            $0.isFlushScheduled = true
        }
        await store.send(.systemGestureTapped(.nextSpace))
        await flush(store, clock)
        #expect(await spy.batches == [[.click(button: .right, count: 1)]])
    }

    @Test func togglesAreLockedWithoutPlus() async {
        let state = isolatedControllingState(entitled: false)
        let store = makeStore(initialState: state, spy: TrackpadConnectionSpy())

        await store.send(.pinchToZoomToggled(false))
        await store.send(.threeFingerDragToggled(false))
        await store.send(.fourFingerGesturesToggled(false))
        #expect(store.state.pinchToZoomEnabled)
        #expect(store.state.threeFingerDragEnabled)
        #expect(store.state.fourFingerGesturesEnabled)
    }

    @Test(arguments: [
        RemoteTrackpadFeature.Action.pinchToZoomToggled(true),
        .threeFingerDragToggled(true),
        .fourFingerGesturesToggled(true),
    ])
    func turningAGestureOnWithoutPlusOpensThePaywall(action: RemoteTrackpadFeature.Action) async {
        var state = isolatedControllingState(entitled: false)
        state.isSettingsPresented = true
        let store = makeStore(initialState: state, spy: TrackpadConnectionSpy())

        await store.send(action) { $0.isPaywallPresented = true }
        await store.send(.paywallPresentationChanged(false)) { $0.isPaywallPresented = false }
    }

    @Test func closingSettingsAlsoClosesThePaywall() async {
        var state = isolatedControllingState(entitled: false)
        state.isSettingsPresented = true
        state.isPaywallPresented = true
        let store = makeStore(initialState: state, spy: TrackpadConnectionSpy())

        await store.send(.settingsPresentationChanged(false)) {
            $0.isSettingsPresented = false
            $0.isPaywallPresented = false
        }
    }

    @Test func plusUsersCanTurnGesturesOffAndOn() async {
        let state = isolatedControllingState()
        let store = makeStore(initialState: state, spy: TrackpadConnectionSpy())

        await store.send(.threeFingerDragToggled(false)) {
            $0.$threeFingerDragEnabled.withLock { $0 = false }
        }
        #expect(store.state.gestureOptions.threeFingerDrag == false)
        await store.send(.threeFingerDragToggled(true)) {
            $0.$threeFingerDragEnabled.withLock { $0 = true }
        }
        await store.send(.fourFingerGesturesToggled(false)) {
            $0.$fourFingerGesturesEnabled.withLock { $0 = false }
        }
        #expect(store.state.gestureOptions == .init(pinchToZoom: true, threeFingerDrag: true, fourFingerGestures: false))
    }

    @Test func settingsSheetOpensAndCloses() async {
        let store = makeStore(initialState: isolatedControllingState(), spy: TrackpadConnectionSpy())
        await store.send(.settingsButtonTapped) { $0.isSettingsPresented = true }
        await store.send(.settingsPresentationChanged(false)) { $0.isSettingsPresented = false }
    }

    @Test func pinchStepsMapToZoom() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures([.pinch(step: 1), .pinch(step: 1), .pinch(step: -1)])) {
            $0.queue.append(.zoom(step: 1))
            $0.queue.append(.zoom(step: 1))
            $0.queue.append(.zoom(step: -1))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        #expect(await spy.batches == [[.zoom(step: 1), .zoom(step: 1), .zoom(step: -1)]])
    }

    @Test func dragHoldsAndReleasesTheLeftButtonOnce() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures([.dragBegan, .dragBegan, .pointer(dx: 5, dy: 0)])) {
            $0.heldButton = .left
            $0.queue.append(.buttonDown(.left))
            $0.queue.append(.move(dx: 5, dy: 0))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        await store.send(.gestures([.dragEnded, .dragEnded])) {
            $0.heldButton = nil
            $0.queue.append(.buttonUp(.left))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        #expect(await spy.batches == [[.buttonDown(.left), .move(dx: 5, dy: 0)], [.buttonUp(.left)]])
    }

    // MARK: Leaving the active state

    @Test func dragReleasedWhenHidden() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures([.dragBegan])) {
            $0.heldButton = .left
            $0.queue.append(.buttonDown(.left))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.heldButton = nil
            $0.status = nil
        }
        await store.finish()
        #expect(await spy.batches == [[.buttonDown(.left)], [.buttonUp(.left)]])
    }

    @Test func hidingBeforeFlushDropsQueuedInputButStillReleases() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures([.dragBegan, .pointer(dx: 3, dy: 3)])) {
            $0.heldButton = .left
            $0.queue.append(.buttonDown(.left))
            $0.queue.append(.move(dx: 3, dy: 3))
            $0.isFlushScheduled = true
        }
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.heldButton = nil
            $0.status = nil
            $0.queue.removeAll()
            $0.isFlushScheduled = false
        }
        await clock.advance(by: .milliseconds(100))
        await store.finish()
        #expect(await spy.batches == [[.buttonUp(.left)]])
    }

    @Test func hidingWithAnUnsentReleaseStillReleases() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures([.dragBegan])) {
            $0.heldButton = .left
            $0.queue.append(.buttonDown(.left))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        await store.send(.gestures([.dragEnded])) {
            $0.heldButton = nil
            $0.queue.append(.buttonUp(.left))
            $0.isFlushScheduled = true
        }
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.status = nil
            $0.queue.removeAll()
            $0.isFlushScheduled = false
        }
        await clock.advance(by: .milliseconds(100))
        await store.finish()
        #expect(await spy.batches == [[.buttonDown(.left)], [.buttonUp(.left)]])
    }

    @Test func hidingWithoutHeldInputSendsNothing() async {
        let spy = TrackpadConnectionSpy()
        let store = makeStore(initialState: controllingState(), spy: spy)

        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.status = nil
        }
        await store.finish()
        #expect(await spy.batches.isEmpty)
    }

    @Test(arguments: [0, 1, 2])
    func disconnectClearsHeldButtonWithoutSending(kind: Int) async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)
        let event: (UUID) -> RemoteConnectionEvent = {
            switch kind {
            case 0: .offline($0, nil)
            case 1: .revoked($0)
            default: .connecting($0)
            }
        }
        let expectedState: DashboardFeature.ConnectionState = switch kind {
        case 0: .offline(nil)
        case 1: .revoked
        default: .connecting
        }

        await store.send(.gestures([.dragBegan])) {
            $0.heldButton = .left
            $0.queue.append(.buttonDown(.left))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        await store.send(.connectionEvent(event(otherMacID)))
        await store.send(.connectionEvent(event(macID))) {
            $0.connectionState = expectedState
            $0.heldButton = nil
            $0.status = nil
        }
        await store.finish()
        // The Mac releases held buttons itself when the session ends.
        #expect(await spy.batches == [[.buttonDown(.left)]])
    }

    // MARK: Momentum

    @Test func slowScrollEndsWithoutMomentum() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures([
            .scroll(dx: 0, dy: 0, phase: .began),
            .scroll(dx: 0, dy: 0.2, phase: .changed),
            .scroll(dx: 0, dy: 0, phase: .ended),
        ])) {
            $0.queue.append(.scroll(dx: 0, dy: 0, phase: .began))
            $0.queue.append(.scroll(dx: 0, dy: 0.2, phase: .changed))
            $0.queue.append(.scroll(dx: 0, dy: 0, phase: .ended))
            $0.isFlushScheduled = true
        }
        await flush(store, clock)
        await clock.advance(by: .milliseconds(200))
        #expect(await spy.batches.count == 1)
    }

    @Test func momentumDecaysAndEnds() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.gestures(fastScroll)) {
            $0.isMomentumActive = true
            $0.scrollVelocity = fastScrollVelocity
        }
        await clock.advance(by: .seconds(1))
        await store.skipReceivedActions()
        await store.finish()

        #expect(store.state.isMomentumActive == false)
        #expect(store.state.scrollVelocity == .zero)
        let events = await spy.batches.flatMap { $0 }
        #expect(Array(events.prefix(3)) == [
            .scroll(dx: 0, dy: 0, phase: .began),
            .scroll(dx: 0, dy: 1, phase: .changed),
            .scroll(dx: 0, dy: 0, phase: .ended),
        ])
        #expect(events.last == .scroll(dx: 0, dy: 0, phase: .momentumEnded))
        let momentum = events.compactMap { event -> Double? in
            guard case let .scroll(_, dy, .momentum) = event else { return nil }
            return dy
        }
        #expect(momentum.isEmpty == false)
        #expect(momentum.allSatisfy { $0 > 0 })
        #expect(abs(momentum.reduce(0, +) - expectedMomentumTravel()) < 1e-9)
    }

    @Test func newScrollCancelsMomentum() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures(fastScroll)) {
            for event in fastScrollEvents { $0.queue.append(event) }
            $0.scrollVelocity = fastScrollVelocity
            $0.isMomentumActive = true
            $0.isFlushScheduled = true
        }
        await store.send(.gestures([.scroll(dx: 0, dy: 2, phase: .began)])) {
            $0.queue.append(.scroll(dx: 0, dy: 0, phase: .momentumEnded))
            $0.queue.append(.scroll(dx: 0, dy: 2, phase: .began))
            $0.scrollVelocity = .zero
            $0.isMomentumActive = false
        }
        await flush(store, clock)
        // No momentum tick fires after the cancel.
        await clock.advance(by: .milliseconds(200))
        #expect(await spy.batches == [fastScrollEvents + [
            .scroll(dx: 0, dy: 0, phase: .momentumEnded),
            .scroll(dx: 0, dy: 2, phase: .began),
        ]])
    }

    @Test func hidingDuringMomentumStopsItAndEndsItOnTheMac() async {
        let spy = TrackpadConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: controllingState(), spy: spy, clock: clock)

        await store.send(.gestures(fastScroll)) {
            for event in fastScrollEvents { $0.queue.append(event) }
            $0.scrollVelocity = fastScrollVelocity
            $0.isMomentumActive = true
            $0.isFlushScheduled = true
        }
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.queue.removeAll()
            $0.isFlushScheduled = false
            $0.scrollVelocity = .zero
            $0.isMomentumActive = false
            $0.status = nil
        }
        await clock.advance(by: .milliseconds(200))
        await store.finish()
        #expect(await spy.batches == [[.scroll(dx: 0, dy: 0, phase: .momentumEnded)]])
    }

    // MARK: Send failures

    @Test func upgradeErrorOnSendClearsQueueAndShowsMessage() async {
        var state = controllingState()
        state.isSending = true
        state.queue.append(.move(dx: 1, dy: 0))
        let store = TestStore(initialState: state) { RemoteTrackpadFeature() }
        let error = RemoteProtocolError(code: .upgradeRequired, message: "Trackpad requires a newer OnlySwitch")

        await store.send(.sendFinished(error)) {
            $0.isSending = false
            $0.queue.removeAll()
            $0.availabilityMessage = upgradeMessage
        }
    }

    @Test func unexpectedSendErrorIsReportedAsExecutionFailure() async {
        let clock = TestClock()
        let store = TestStore(initialState: controllingState()) { RemoteTrackpadFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.remoteConnection.sendTrackpad = { _ in throw URLError(.networkConnectionLost) }
        }

        await store.send(.gestures([.pointer(dx: 1, dy: 0)])) {
            $0.queue.append(.move(dx: 1, dy: 0))
            $0.isFlushScheduled = true
        }
        await clock.advance(by: RemoteTrackpadFeature.flushInterval)
        await store.receive(.flushTick) {
            $0.isFlushScheduled = false
            $0.queue.removeAll()
            $0.isSending = true
        }
        await store.receive(.sendFinished(.init(code: .executionFailed, message: "Trackpad events could not be sent"))) {
            $0.isSending = false
        }
    }

    // MARK: Helpers

    private var fastScroll: [RemoteTrackpadGesture] {
        [
            .scroll(dx: 0, dy: 0, phase: .began),
            .scroll(dx: 0, dy: 1, phase: .changed),
            .scroll(dx: 0, dy: 0, phase: .ended),
        ]
    }

    private var fastScrollEvents: [RemoteTrackpadEvent] {
        [
            .scroll(dx: 0, dy: 0, phase: .began),
            .scroll(dx: 0, dy: 1, phase: .changed),
            .scroll(dx: 0, dy: 0, phase: .ended),
        ]
    }

    /// The reducer's smoothed velocity after one 1-point `.changed` sample from rest.
    private var fastScrollVelocity: CGVector {
        CGVector(dx: 0, dy: 0 * 0.5 + 1 / RemoteTrackpadFeature.assumedSampleInterval * 0.5)
    }

    private func expectedMomentumTravel() -> Double {
        var speed = fastScrollVelocity.dy
        var travel = 0.0
        while true {
            speed *= RemoteTrackpadFeature.momentumDecay
            guard speed >= RemoteTrackpadFeature.momentumStopSpeed else { return travel }
            travel += speed * RemoteTrackpadFeature.assumedSampleInterval
        }
    }

    /// Advances to the scheduled flush and receives the batch send.
    private func flush(
        _ store: TestStoreOf<RemoteTrackpadFeature>,
        _ clock: TestClock<Duration>,
        after interval: Duration = RemoteTrackpadFeature.flushInterval
    ) async {
        await clock.advance(by: interval)
        await store.receive(.flushTick) {
            $0.isFlushScheduled = false
            $0.queue.removeAll()
            $0.isSending = true
        }
        await store.receive(.sendFinished(nil)) { $0.isSending = false }
    }

    private func makeStore(
        initialState: RemoteTrackpadFeature.State,
        spy: TrackpadConnectionSpy,
        clock: TestClock<Duration> = TestClock()
    ) -> TestStoreOf<RemoteTrackpadFeature> {
        TestStore(initialState: initialState) { RemoteTrackpadFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.remoteConnection.requestTrackpadStatus = { await spy.recordStatus($0) }
            $0.remoteConnection.sendTrackpad = { await spy.recordBatch($0) }
        }
    }

    private func idleState() -> RemoteTrackpadFeature.State {
        var state = RemoteTrackpadFeature.State()
        state.selectedMacID = macID
        state.connectionState = .authenticated
        return state
    }

    private func controllingState() -> RemoteTrackpadFeature.State {
        var state = idleState()
        state.isVisible = true
        state.status = .init(accessibilityGranted: true)
        state.isEntitled = true
        return state
    }

    /// A controlling state whose gesture preferences live in a private, throwaway defaults suite.
    private func isolatedControllingState(
        entitled: Bool = true,
        pinch: Bool = true,
        threeFinger: Bool = true,
        fourFinger: Bool = true
    ) -> RemoteTrackpadFeature.State {
        withDependencies {
            $0.defaultAppStorage = UserDefaults(suiteName: "trackpad-tests-\(UUID().uuidString)")!
        } operation: {
            var state = controllingState()
            state.isEntitled = entitled
            state.$pinchToZoomEnabled.withLock { $0 = pinch }
            state.$threeFingerDragEnabled.withLock { $0 = threeFinger }
            state.$fourFingerGesturesEnabled.withLock { $0 = fourFinger }
            return state
        }
    }
}

private actor TrackpadConnectionSpy {
    private(set) var statusPrompts: [Bool] = []
    private(set) var batches: [[RemoteTrackpadEvent]] = []

    func recordStatus(_ prompt: Bool) { statusPrompts.append(prompt) }
    func recordBatch(_ events: [RemoteTrackpadEvent]) { batches.append(events) }
}

private actor SendGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard isOpen == false else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters.removeAll()
    }
}
