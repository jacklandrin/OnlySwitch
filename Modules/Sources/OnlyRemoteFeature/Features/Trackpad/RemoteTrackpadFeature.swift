import ComposableArchitecture
import CoreGraphics
import Foundation
import RemoteCore

@Reducer
struct RemoteTrackpadFeature {
    @ObservableState
    struct State: Equatable {
        var selectedMacID: UUID?
        var connectionState: DashboardFeature.ConnectionState = .idle
        var isVisible = false
        var status: RemoteTrackpadStatus?
        var availabilityMessage: String?
        var queue = RemoteTrackpadEventQueue()
        var isSending = false
        var isFlushScheduled = false
        var heldButton: RemoteTrackpadButton?
        /// Smoothed scroll velocity (points per second) used to synthesize momentum after `.ended`.
        var scrollVelocity: CGVector = .zero
        var isMomentumActive = false

        var isActive: Bool { isVisible && selectedMacID != nil && connectionState == .authenticated }
        var canControl: Bool { isActive && status?.accessibilityGranted == true }
    }

    enum Action: Equatable {
        case visibilityChanged(Bool)
        case connectionEvent(RemoteConnectionEvent)
        case gestures([RemoteTrackpadGesture])
        case checkAgainTapped
        case statusRequestFailed(RemoteProtocolError)
        case flushTick
        case sendFinished(RemoteProtocolError?)
        case momentumTick
    }

    static let flushInterval: Duration = .milliseconds(8)
    static let momentumInterval: Duration = .milliseconds(16)
    /// Per-tick velocity multiplier while momentum scrolling.
    static let momentumDecay = 0.92
    /// Points per second below which momentum stops (and below which `.ended` starts none).
    static let momentumStopSpeed = 20.0
    /// Assumed touch sampling cadence used to turn scroll deltas into a velocity.
    static let assumedSampleInterval = 0.016

    @Dependency(\.remoteConnection) private var connection
    @Dependency(\.continuousClock) private var clock
    private enum CancelID: Hashable { case flush, momentum, send, status }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case let .visibilityChanged(isVisible):
                let wasActive = state.isActive
                state.isVisible = isVisible
                if isVisible, state.isActive, wasActive == false {
                    state.availabilityMessage = nil
                    return requestStatus(prompt: true)
                }
                if isVisible == false { return leaveActive(&state, sendRelease: true) }
                return .none

            case let .connectionEvent(event):
                return handle(event, state: &state)

            case let .gestures(gestures):
                guard state.canControl else { return .none }
                var effects: [Effect<Action>] = []
                for gesture in gestures { effects.append(apply(gesture, to: &state)) }
                return .merge(effects + [scheduleFlush(&state)])

            case .checkAgainTapped:
                guard state.isActive else { return .none }
                return requestStatus(prompt: true)

            case let .statusRequestFailed(error):
                if Self.isUpgradeError(error) { state.availabilityMessage = Self.upgradeMessage }
                return .none

            case .flushTick:
                state.isFlushScheduled = false
                guard state.isActive, state.isSending == false, state.queue.isEmpty == false else { return .none }
                let batch = state.queue.takeBatch()
                state.isSending = true
                return send(batch)

            case let .sendFinished(error):
                state.isSending = false
                if let error {
                    state.queue.removeAll()
                    if Self.isUpgradeError(error) { state.availabilityMessage = Self.upgradeMessage }
                    return .none
                }
                guard state.queue.isEmpty == false else { return .none }
                return .send(.flushTick)

            case .momentumTick:
                return momentumTick(&state)
            }
        }
    }

    // MARK: Connection events

    private func handle(_ event: RemoteConnectionEvent, state: inout State) -> Effect<Action> {
        switch event {
        case let .authenticated(id):
            guard id == state.selectedMacID else { return .none }
            state.connectionState = .authenticated
            return state.isVisible ? requestStatus(prompt: false) : .none
        case let .trackpad(id, status):
            guard id == state.selectedMacID else { return .none }
            state.status = status
            if status.accessibilityGranted { state.availabilityMessage = nil }
            return .none
        case let .connecting(id), let .sessionStarted(id, _):
            guard id == state.selectedMacID else { return .none }
            state.connectionState = .connecting
            return leaveActive(&state, sendRelease: false)
        case let .offline(id, reason):
            guard id == state.selectedMacID else { return .none }
            state.connectionState = .offline(reason)
            return leaveActive(&state, sendRelease: false)
        case let .revoked(id):
            guard id == state.selectedMacID else { return .none }
            state.connectionState = .revoked
            return leaveActive(&state, sendRelease: false)
        case .persistenceRestored, .catalog, .catalogInvalidated, .statusSnapshot, .status, .action,
             .soundMixer, .systemMonitor, .brightness, .screenshots, .aphroditeLibraryChanged:
            return .none
        }
    }

    /// Cancels timers, clears queued input and status, and (best effort) releases a held button.
    private func leaveActive(_ state: inout State, sendRelease: Bool) -> Effect<Action> {
        // A queued (unsent) release would be dropped with the queue, so it is re-sent here too;
        // the Mac ignores a release for a button it does not hold.
        let queued = state.queue.events
        let momentumEnded = RemoteTrackpadEvent.scroll(dx: 0, dy: 0, phase: .momentumEnded)
        var pending: [RemoteTrackpadEvent] = []
        if state.heldButton != nil || queued.contains(.buttonUp(.left)) { pending.append(.buttonUp(.left)) }
        if state.isMomentumActive || queued.contains(momentumEnded) { pending.append(momentumEnded) }
        let release = pending
        let shouldRelease = sendRelease && release.isEmpty == false && state.connectionState == .authenticated
        state.queue.removeAll()
        state.isSending = false
        state.isFlushScheduled = false
        state.heldButton = nil
        state.isMomentumActive = false
        state.scrollVelocity = .zero
        state.status = nil
        state.availabilityMessage = nil
        let cancels: Effect<Action> = .merge(
            .cancel(id: CancelID.flush),
            .cancel(id: CancelID.momentum),
            .cancel(id: CancelID.send),
            .cancel(id: CancelID.status)
        )
        guard shouldRelease else { return cancels }
        return .concatenate(
            cancels,
            .run { [connection] _ in try? await connection.sendTrackpad(release) }
        )
    }

    // MARK: Gestures

    private func apply(_ gesture: RemoteTrackpadGesture, to state: inout State) -> Effect<Action> {
        switch gesture {
        case let .pointer(dx, dy):
            state.queue.append(.move(dx: dx, dy: dy))
        case let .tap(fingers, count):
            switch fingers {
            case 1: state.queue.append(.click(button: .left, count: count))
            case 2: state.queue.append(.click(button: .right, count: 1))
            default: break
            }
        case .dragBegan:
            guard state.heldButton == nil else { return .none }
            state.heldButton = .left
            state.queue.append(.buttonDown(.left))
        case .dragEnded:
            guard let button = state.heldButton else { return .none }
            state.heldButton = nil
            state.queue.append(.buttonUp(button))
        case let .scroll(dx, dy, phase):
            return applyScroll(dx: dx, dy: dy, phase: phase, state: &state)
        case let .pinch(step):
            state.queue.append(.zoom(step: step))
        case let .swipe(_, direction):
            // Swiping left reveals the Space to the right, as on a real trackpad.
            switch direction {
            case .up: state.queue.append(.system(.missionControl))
            case .down: state.queue.append(.system(.appExpose))
            case .left: state.queue.append(.system(.nextSpace))
            case .right: state.queue.append(.system(.previousSpace))
            }
        }
        return .none
    }

    private func applyScroll(
        dx: Double,
        dy: Double,
        phase: RemoteTrackpadScrollPhase,
        state: inout State
    ) -> Effect<Action> {
        switch phase {
        case .began:
            var cancel: Effect<Action> = .none
            if state.isMomentumActive {
                state.isMomentumActive = false
                state.queue.append(.scroll(dx: 0, dy: 0, phase: .momentumEnded))
                cancel = .cancel(id: CancelID.momentum)
            }
            state.scrollVelocity = .zero
            state.queue.append(.scroll(dx: dx, dy: dy, phase: .began))
            return cancel
        case .changed:
            let interval = Self.assumedSampleInterval
            state.scrollVelocity = CGVector(
                dx: state.scrollVelocity.dx * 0.5 + dx / interval * 0.5,
                dy: state.scrollVelocity.dy * 0.5 + dy / interval * 0.5
            )
            state.queue.append(.scroll(dx: dx, dy: dy, phase: .changed))
            return .none
        case .ended:
            state.queue.append(.scroll(dx: dx, dy: dy, phase: .ended))
            let velocity = state.scrollVelocity
            guard hypot(velocity.dx, velocity.dy) > Self.momentumStopSpeed else {
                state.scrollVelocity = .zero
                return .none
            }
            state.isMomentumActive = true
            return scheduleMomentumTick()
        case .momentum, .momentumEnded:
            return .none
        }
    }

    private func momentumTick(_ state: inout State) -> Effect<Action> {
        guard state.isMomentumActive else { return .none }
        let velocity = CGVector(
            dx: state.scrollVelocity.dx * Self.momentumDecay,
            dy: state.scrollVelocity.dy * Self.momentumDecay
        )
        state.scrollVelocity = velocity
        let interval = Self.assumedSampleInterval
        if hypot(velocity.dx, velocity.dy) < Self.momentumStopSpeed {
            state.queue.append(.scroll(dx: 0, dy: 0, phase: .momentumEnded))
            state.isMomentumActive = false
            state.scrollVelocity = .zero
            return scheduleFlush(&state)
        }
        state.queue.append(.scroll(dx: velocity.dx * interval, dy: velocity.dy * interval, phase: .momentum))
        return .merge(scheduleMomentumTick(), scheduleFlush(&state))
    }

    // MARK: Effects

    private func scheduleMomentumTick() -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: Self.momentumInterval)
            await send(.momentumTick)
        }
        .cancellable(id: CancelID.momentum, cancelInFlight: true)
    }

    private func scheduleFlush(_ state: inout State) -> Effect<Action> {
        guard state.isFlushScheduled == false else { return .none }
        state.isFlushScheduled = true
        return .run { [clock] send in
            try await clock.sleep(for: Self.flushInterval)
            await send(.flushTick)
        }
        .cancellable(id: CancelID.flush, cancelInFlight: true)
    }

    private func send(_ batch: [RemoteTrackpadEvent]) -> Effect<Action> {
        .run { [connection] send in
            do {
                try await connection.sendTrackpad(batch)
                await send(.sendFinished(nil))
            } catch let error as RemoteProtocolError {
                await send(.sendFinished(error))
            } catch is CancellationError {
            } catch {
                await send(.sendFinished(.init(code: .executionFailed, message: "Trackpad events could not be sent")))
            }
        }
        .cancellable(id: CancelID.send, cancelInFlight: true)
    }

    private func requestStatus(prompt: Bool) -> Effect<Action> {
        .run { [connection] send in
            do {
                try await connection.requestTrackpadStatus(prompt)
            } catch let error as RemoteProtocolError {
                await send(.statusRequestFailed(error))
            } catch {
            }
        }
        .cancellable(id: CancelID.status, cancelInFlight: true)
    }

    private static var upgradeMessage: String {
        String(localized: "This Mac needs a newer OnlySwitch version to use Trackpad.")
    }

    private static func isUpgradeError(_ error: RemoteProtocolError) -> Bool {
        error.code == .upgradeRequired || error.code == .actionNotSupported
    }
}
