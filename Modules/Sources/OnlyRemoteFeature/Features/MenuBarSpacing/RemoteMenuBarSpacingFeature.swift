import ComposableArchitecture
import Foundation
import RemoteCore

/// The Mac's menu bar spacing: a slider, and restarting the apps that still use the old value.
/// Modelled on Brightness: it streams only while visible, and Plus gates every change.
@Reducer
struct RemoteMenuBarSpacingFeature {
    @ObservableState
    struct State: Equatable {
        var selectedMacID: UUID?
        var connectionState: DashboardFeature.ConnectionState = .idle
        var isVisible = false
        /// OnlyRemote Plus lets the user change things; without it the tab still shows the Mac's state.
        var isEntitled = false
        /// A subscription request was sent and not yet withdrawn; snapshots are accepted from this point.
        var isStreamRequested = false
        var isStreaming = false
        var snapshot: RemoteMenuBarSpacingSnapshot?
        var availabilityMessage: String?
        var commandError: String?
        /// The optimistic value of a slider change.
        var draftSpacing: Int?
        var isDragging = false
        /// IDs of the apps ticked in the sheet.
        var selection: Set<String> = []
        var isConfirming = false
        /// Whether the list in the sheet is the Mac's answer for the current spacing.
        var appList = AppList.current
        /// An apply was sent; the Mac refuses one without a reply.
        var awaitsRun = false
        @ObservationStateIgnored var sentSpacing = SentSpacing()

        var spacing: Int? { draftSpacing ?? snapshot?.spacing }
        var apps: [RemoteMenuBarSpacingApp] { snapshot?.apps ?? [] }

        var shouldStream: Bool {
            isVisible && selectedMacID != nil && connectionState == .authenticated
        }

        var canSendCommands: Bool { isStreaming && snapshot != nil }
        /// Nothing may be changed while the Mac reopens apps.
        var canChange: Bool { canSendCommands && snapshot?.isApplying == false }
        /// The ticked apps the sheet shows, in the order of the list.
        var confirmedAppIDs: [String] { apps.map(\.id).filter(selection.contains) }
        var awaitsAppList: Bool { appList == .requested || appList == .updating }
        var canConfirm: Bool {
            isConfirming && isEntitled && canChange && appList == .current
                && snapshot?.isUpdatingApps == false && confirmedAppIDs.isEmpty == false
        }

        mutating func closeConfirmation() {
            isConfirming = false
            selection = []
            appList = .current
        }
    }

    enum Action: Equatable {
        case visibilityChanged(Bool)
        case entitlementChanged(Bool)
        case connectionEvent(RemoteConnectionEvent)
        case streamingResponse(Result<Bool, RemoteProtocolError>)
        case spacingChanged(Int)
        case spacingCommitted
        case resetTapped
        case applyTapped
        case selectionToggled(String)
        case applyConfirmed
        case appListRetryTapped
        case appListTimedOut
        case draftExpired
        case applyTimedOut
        case confirmationDismissed
        case commandFinished(RemoteProtocolError?)
        case delegate(Delegate)

        enum Delegate: Equatable { case plusRequired }
    }

    static let debounce: Duration = .milliseconds(60)
    /// How long a released value waits for the Mac to confirm it; a refused command gets no reply.
    static let draftTimeout: Duration = .seconds(2)
    /// How long the sheet waits while the Mac looks for apps.
    static let appListTimeout: Duration = .seconds(15)
    static let applyTimeout: Duration = .seconds(3)
    static let spacingRange = 0 ... 24
    static let defaultSpacing = 16

    /// Where a spacing sits on the shared 0...100 slider.
    static func sliderValue(for spacing: Int) -> Double {
        Double(spacing) * 100 / Double(spacingRange.upperBound)
    }

    static func spacing(forSliderValue value: Double) -> Int {
        clamped(Int((value * Double(spacingRange.upperBound) / 100).rounded()))
    }

    private static func clamped(_ spacing: Int) -> Int {
        min(max(spacing, spacingRange.lowerBound), spacingRange.upperBound)
    }

    /// For the root: a change that still waits for its debounce must not reach another Mac.
    static var cancelPendingCommands: Effect<Action> {
        .merge(
            .cancel(id: CancelID.spacing), .cancel(id: CancelID.apps),
            .cancel(id: CancelID.draft), .cancel(id: CancelID.appList), .cancel(id: CancelID.run)
        )
    }

    @Dependency(\.remoteConnection) private var connection
    @Dependency(\.continuousClock) private var clock
    private enum CancelID: Hashable { case streaming, spacing, apps, draft, appList, run }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .spacingChanged, .resetTapped, .applyTapped, .appListRetryTapped:
                if state.isEntitled == false { return .send(.delegate(.plusRequired)) }
            default:
                break
            }

            switch action {
            case .delegate:
                return .none

            case let .visibilityChanged(isVisible):
                state.isVisible = isVisible
                if isVisible == false {
                    state.isDragging = false
                    state.awaitsRun = false
                    state.closeConfirmation()
                    return .merge(.cancel(id: CancelID.appList), .cancel(id: CancelID.run), reconcile(&state))
                }
                return reconcile(&state)

            case let .entitlementChanged(isEntitled):
                state.isEntitled = isEntitled
                guard isEntitled == false else { return .none }
                state.closeConfirmation()
                state.awaitsRun = false
                state.draftSpacing = nil
                state.isDragging = false
                state.sentSpacing.value.setValue(nil)
                return Self.cancelPendingCommands

            case .streamingResponse(.success):
                guard state.isStreamRequested, state.shouldStream else { return .none }
                state.isStreaming = true
                return .none

            case let .streamingResponse(.failure(error)):
                state.isStreaming = false
                if error.code == .upgradeRequired || error.code == .actionNotSupported {
                    state.availabilityMessage = String(localized: "This Mac needs a newer OnlySwitch version to use Menu Bar Spacing.")
                } else {
                    state.availabilityMessage = error.message
                }
                return .none

            case let .connectionEvent(event):
                return handle(event, state: &state)

            case let .spacingChanged(spacing):
                let spacing = Self.clamped(spacing)
                // The slider reports many positions for one whole number.
                guard state.canChange, spacing != state.spacing else { return .none }
                state.draftSpacing = spacing
                state.isDragging = true
                state.sentSpacing.value.setValue(nil)
                return .merge(.cancel(id: CancelID.draft), send(spacing, sent: state.sentSpacing, debounced: true))

            case .spacingCommitted:
                state.isDragging = false
                // Plus may lapse mid-drag; the release must not send the draft made before it did.
                guard state.isEntitled else {
                    state.draftSpacing = nil
                    return .none
                }
                guard state.canChange, let spacing = state.draftSpacing else { return .none }
                guard state.sentSpacing.value.value != spacing else { return expireDraft() }
                return .merge(expireDraft(), send(spacing, sent: state.sentSpacing, debounced: false))

            case .resetTapped:
                guard state.canChange else { return .none }
                state.draftSpacing = Self.defaultSpacing
                state.isDragging = false
                state.sentSpacing.value.setValue(nil)
                return .merge(
                    expireDraft(),
                    command(.reset).cancellable(id: CancelID.spacing, cancelInFlight: true)
                )

            case .applyTapped:
                guard state.canChange, let snapshot = state.snapshot,
                      snapshot.appsStatus != .needsAccessibility else { return .none }
                state.isConfirming = true
                return requestAppList(&state)

            case .appListRetryTapped:
                guard state.isConfirming, state.canChange else { return .none }
                return requestAppList(&state)

            case .appListTimedOut:
                guard state.isConfirming, state.awaitsAppList else { return .none }
                state.appList = .unanswered(sawUpdate: state.appList == .updating)
                return .none

            case .draftExpired:
                guard state.isDragging == false else { return .none }
                state.draftSpacing = nil
                return resolveAppList(&state)

            case let .selectionToggled(id):
                guard state.isConfirming, state.appList == .current, state.apps.contains(where: { $0.id == id }) else { return .none }
                state.selection.formSymmetricDifference([id])
                return .none

            case .applyConfirmed:
                let ids = state.confirmedAppIDs
                guard state.canConfirm else { return .none }
                state.closeConfirmation()
                state.awaitsRun = true
                return .merge(
                    .cancel(id: CancelID.appList),
                    command(.apply(appIDs: ids)).cancellable(id: CancelID.apps),
                    .run { [clock] send in
                        try await clock.sleep(for: Self.applyTimeout)
                        await send(.applyTimedOut)
                    }
                    .cancellable(id: CancelID.run, cancelInFlight: true)
                )

            case .applyTimedOut:
                guard state.awaitsRun else { return .none }
                state.awaitsRun = false
                state.commandError = String(localized: "Your Mac did not answer in time.")
                return .none

            case .confirmationDismissed:
                state.closeConfirmation()
                return .cancel(id: CancelID.appList)

            case let .commandFinished(error):
                state.commandError = error?.message
                // A refused change falls back to what the Mac has.
                if error != nil, state.isDragging == false { state.draftSpacing = nil }
                if error != nil, state.awaitsRun {
                    state.awaitsRun = false
                    return .cancel(id: CancelID.run)
                }
                guard error != nil, state.awaitsAppList else { return .none }
                state.appList = .unanswered(sawUpdate: state.appList == .updating)
                return .cancel(id: CancelID.appList)
            }
        }
    }

    private func handle(_ event: RemoteConnectionEvent, state: inout State) -> Effect<Action> {
        switch event {
        case let .authenticated(id):
            guard id == state.selectedMacID else { return .none }
            state.connectionState = .authenticated
            return reconcile(&state)
        case let .menuBarSpacing(id, snapshot):
            guard id == state.selectedMacID,
                  state.isStreamRequested,
                  snapshot.revision >= state.snapshot?.revision ?? 0 else { return .none }
            return apply(snapshot, to: &state)
        case let .connecting(id), let .sessionStarted(id, _):
            guard id == state.selectedMacID else { return .none }
            return resetTransientState(&state, connectionState: .connecting)
        case let .offline(id, reason):
            guard id == state.selectedMacID else { return .none }
            return resetTransientState(&state, connectionState: .offline(reason))
        case let .revoked(id):
            guard id == state.selectedMacID else { return .none }
            return resetTransientState(&state, connectionState: .revoked)
        case .persistenceRestored, .catalog, .catalogInvalidated, .statusSnapshot, .status, .action,
             .soundMixer, .systemMonitor, .brightness, .trackpad, .screenshots, .aphroditeLibraryChanged, .skywalkVoice,
             .homeAssistant, .homeAssistantResult:
            return .none
        }
    }

    private func apply(_ snapshot: RemoteMenuBarSpacingSnapshot, to state: inout State) -> Effect<Action> {
        let previousSpacing = state.snapshot?.spacing
        state.snapshot = snapshot
        var effects: [Effect<Action>] = []
        if state.awaitsRun, snapshot.isApplying {
            state.awaitsRun = false
            effects.append(.cancel(id: CancelID.run))
        }
        // A snapshot made before the release reached the Mac must not move the slider back.
        if state.isDragging == false, snapshot.spacing == state.draftSpacing || snapshot.isApplying {
            state.draftSpacing = nil
            effects.append(.cancel(id: CancelID.draft))
        }
        // What left the list is no longer chosen; what is new is not chosen by itself.
        state.selection.formIntersection(snapshot.apps.map(\.id))
        guard state.isConfirming else { return .merge(effects) }

        if snapshot.appsStatus == .needsAccessibility {
            state.closeConfirmation()
            return .merge(effects + [.cancel(id: CancelID.appList)])
        }
        if snapshot.isUpdatingApps {
            switch state.appList {
            case .current:
                // The Mac started again, so what the sheet shows may belong to an earlier spacing.
                state.appList = .updating
                state.selection = []
                effects.append(expireAppList())
            case .requested:
                state.appList = .updating
            case .unanswered:
                state.appList = .unanswered(sawUpdate: true)
            case .updating:
                break
            }
        } else if state.appList == .current, snapshot.spacing != previousSpacing {
            preselect(&state)
        }
        effects.append(resolveAppList(&state))
        return .merge(effects)
    }

    /// Takes the Mac's answer, if this is it.
    private func resolveAppList(_ state: inout State) -> Effect<Action> {
        guard state.isConfirming,
              state.appList == .updating || state.appList == .unanswered(sawUpdate: true),
              state.draftSpacing == nil,
              let snapshot = state.snapshot, snapshot.isUpdatingApps == false,
              snapshot.appsStatus == .complete || snapshot.appsStatus == .incomplete else { return .none }
        state.appList = .current
        preselect(&state)
        return .cancel(id: CancelID.appList)
    }

    private func preselect(_ state: inout State) {
        state.selection = Set(state.apps.filter { $0.isPending && $0.needsCare == false }.map(\.id))
    }

    /// Sends a spacing that still waits for its debounce, then asks the Mac to judge the apps again.
    private func requestAppList(_ state: inout State) -> Effect<Action> {
        state.appList = .requested
        state.selection = []
        state.isDragging = false
        guard let draft = state.draftSpacing, state.sentSpacing.value.value != draft else {
            return .merge(
                state.draftSpacing == nil ? .none : expireDraft(),
                command(.refreshApps).cancellable(id: CancelID.apps, cancelInFlight: true),
                expireAppList()
            )
        }
        let sent = state.sentSpacing
        sent.value.setValue(draft)
        return .merge(
            .cancel(id: CancelID.spacing),
            expireDraft(),
            expireAppList(),
            .run { [connection] send in
                do {
                    try await connection.sendMenuBarSpacing(.setSpacing(draft))
                    try await connection.sendMenuBarSpacing(.refreshApps)
                    await send(.commandFinished(nil))
                } catch is CancellationError {
                } catch {
                    sent.value.setValue(nil)
                    await send(.commandFinished(error as? RemoteProtocolError ?? Self.failure))
                }
            }
            .cancellable(id: CancelID.apps, cancelInFlight: true)
        )
    }

    private func expireDraft() -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: Self.draftTimeout)
            await send(.draftExpired)
        }
        .cancellable(id: CancelID.draft, cancelInFlight: true)
    }

    private func expireAppList() -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: Self.appListTimeout)
            await send(.appListTimedOut)
        }
        .cancellable(id: CancelID.appList, cancelInFlight: true)
    }

    private func reconcile(_ state: inout State) -> Effect<Action> {
        if state.shouldStream {
            guard state.isStreamRequested == false else { return .none }
            state.isStreamRequested = true
            state.availabilityMessage = nil
            // A relaunched Mac counts revisions from 1 again, so what was kept would hide all it sends.
            state.snapshot = nil
            state.draftSpacing = nil
            state.isDragging = false
            state.sentSpacing.value.setValue(nil)
            return setStreaming(true)
        }
        guard state.isStreamRequested else { return .cancel(id: CancelID.streaming) }
        state.isStreamRequested = false
        state.isStreaming = false
        return state.connectionState == .authenticated ? setStreaming(false) : .cancel(id: CancelID.streaming)
    }

    private func setStreaming(_ enabled: Bool) -> Effect<Action> {
        .run { [connection] send in
            do {
                try await connection.setMenuBarSpacingStreaming(enabled)
                if enabled { await send(.streamingResponse(.success(true))) }
            } catch let error as RemoteProtocolError {
                if enabled { await send(.streamingResponse(.failure(error))) }
            } catch is CancellationError {
            } catch {
                if enabled { await send(.streamingResponse(.failure(Self.failure))) }
            }
        }
        .cancellable(id: CancelID.streaming, cancelInFlight: true)
    }

    private static var failure: RemoteProtocolError {
        .init(code: .executionFailed, message: String(localized: "Could not save the spacing. Try again."))
    }

    private func send(_ spacing: Int, sent: SentSpacing, debounced: Bool) -> Effect<Action> {
        .run { [connection, clock] send in
            if debounced { try await clock.sleep(for: Self.debounce) }
            sent.value.setValue(spacing)
            do {
                try await connection.sendMenuBarSpacing(.setSpacing(spacing))
                await send(.commandFinished(nil))
            } catch is CancellationError {
            } catch {
                sent.value.setValue(nil)
                await send(.commandFinished(error as? RemoteProtocolError ?? Self.failure))
            }
        } catch: { _, _ in }
        .cancellable(id: CancelID.spacing, cancelInFlight: true)
    }

    private func command(_ command: RemoteMenuBarSpacingCommand) -> Effect<Action> {
        .run { [connection] send in
            do {
                try await connection.sendMenuBarSpacing(command)
                await send(.commandFinished(nil))
            } catch is CancellationError {
            } catch {
                await send(.commandFinished(error as? RemoteProtocolError ?? Self.failure))
            }
        }
    }

    private func resetTransientState(
        _ state: inout State,
        connectionState: DashboardFeature.ConnectionState
    ) -> Effect<Action> {
        state.connectionState = connectionState
        state.clearLiveData()
        return .merge(.cancel(id: CancelID.streaming), Self.cancelPendingCommands)
    }
}
