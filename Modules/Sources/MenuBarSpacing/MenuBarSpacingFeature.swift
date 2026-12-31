import ComposableArchitecture
import Foundation

@Reducer
public struct MenuBarSpacingFeature {
    @ObservableState
    public struct State: Equatable {
        public var hosts: Set<UUID> = []
        /// The value shown, which may be a draft that is not saved yet.
        public var spacing = MenuBarSpacingLimits.defaultValue
        public var savedSpacing = MenuBarSpacingLimits.defaultValue
        public var ownAppIsPending = false
        public var owners = MenuBarSpacingOwners()
        public var isScanning = false
        public var saveFailed = false
        public var report: MenuBarSpacingReport?
        /// Names of the apps in `report`; a finished run gives the reopened apps new ids.
        public var reportNames: [String: String] = [:]
        public var selection: Set<String> = []
        public var isConfirming = false
        public var isConfirmingRelaunch = false
        public var relaunchFailed = false
        /// A stored value exists that "Reset to Default" would remove.
        public var hasOverride = false

        /// The stored spacing is known; before that `spacing` is only the default.
        public internal(set) var isLoaded = false
        var hasDraft = false
        var savingValue: Int?
        var saveIsDue = false
        var saveRevision = 0
        var scanIsQueued = false
        /// A reset has to be saved even when the value shown does not change.
        var mustSave = false
        /// Confirmed apps that wait for the draft to be saved.
        var queuedIDs: [String]?
        var isRunning = false

        public init() {}

        public var pendingApps: [MenuBarSpacingApp] { owners.apps.filter(\.isPending) }
        public var isApplying: Bool { isRunning || queuedIDs != nil }
        /// The app list, and with it what is pending, may still belong to an earlier spacing.
        public var isUpdatingApps: Bool { hasDraft || savingValue != nil || isScanning || scanIsQueued }
        public var canApply: Bool {
            (owners.status == .complete || owners.status == .incomplete) && owners.apps.isEmpty == false
                && isApplying == false && isScanning == false && hasDraft == false && savingValue == nil
        }
        public var canReset: Bool { (isDefault == false || hasOverride) && isApplying == false }
        public var isDefault: Bool { spacing == MenuBarSpacingLimits.defaultValue }
    }

    public enum Action: Sendable {
        case appeared(hostID: UUID)
        case disappeared(hostID: UUID)
        case loaded(MenuBarSpacingValue, revision: Int)
        case refresh
        case scanned(MenuBarSpacingOwners)
        case overrideChecked(Bool)
        case openTapped(id: String)
        case openResponse(id: String, Bool)
        case spacingChanged(Double)
        case spacingCommitted
        case resetTapped
        case saveRequested
        case saveResponse(Result<MenuBarSpacingValue, any Error>)
        case applyTapped
        case selectionToggled(id: String)
        case applyConfirmed
        case applyRequested(ids: [String])
        case confirmationDismissed
        case reportUpdated(MenuBarSpacingReport)
        case applyFinished
        case relaunchTapped
        case relaunchConfirmed
        case relaunchResponse(Bool)
        case openSettingsTapped
    }

    private enum CancelID: Hashable { case debounce }
    @Dependency(\.menuBarSpacingClient) private var client
    @Dependency(\.continuousClock) private var clock
    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .appeared(let hostID):
                let wasEmpty = state.hosts.isEmpty
                state.hosts.insert(hostID)
                return wasEmpty ? .merge(load(state), scan(&state)) : .none

            case .disappeared(let hostID):
                guard state.hosts.remove(hostID) != nil, state.hosts.isEmpty else { return .none }
                state.isConfirming = false
                state.isConfirmingRelaunch = false
                return saveNow(state)

            case let .loaded(value, revision):
                // A save that started in the meantime knows better.
                guard revision == state.saveRevision else { return .none }
                state.isLoaded = true
                state.savedSpacing = value.spacing
                state.ownAppIsPending = value.ownAppIsPending
                if state.hasDraft == false { state.spacing = shown(value.spacing) }
                return .none

            case .refresh:
                return .merge(load(state), scan(&state))

            case .scanned(let owners):
                state.isScanning = false
                state.owners = owners
                state.selection.formIntersection(owners.apps.map(\.id))
                guard state.scanIsQueued else { return .none }
                state.scanIsQueued = false
                return scan(&state)

            case .overrideChecked(let hasOverride):
                state.hasOverride = hasOverride
                return .none

            case .openTapped(let id):
                guard state.report?.results[id] == .couldNotReopen else { return .none }
                return .run { [client] send in await send(.openResponse(id: id, client.reopen(id))) }

            case let .openResponse(id, opened):
                if opened { state.report?.results[id] = .reopened }
                return .none

            case .spacingChanged(let value):
                return draft(MenuBarSpacingLimits.clamped(value), &state)

            case .resetTapped:
                state.mustSave = state.hasOverride && state.isApplying == false
                return draft(MenuBarSpacingLimits.defaultValue, &state)

            case .spacingCommitted:
                return saveNow(state)

            case .saveRequested:
                return save(&state)

            case .saveResponse(let result):
                return saved(result, &state)

            case .applyTapped:
                guard state.canApply else { return .none }
                state.selection = Set(state.pendingApps.filter { $0.needsCare == false }.map(\.id))
                state.isConfirming = true
                state.isConfirmingRelaunch = false
                return .none

            case .selectionToggled(let id):
                guard state.isConfirming, state.owners.apps.contains(where: { $0.id == id }) else { return .none }
                if state.selection.remove(id) == nil { state.selection.insert(id) }
                return .none

            case .applyConfirmed:
                guard state.isConfirming else { return .none }
                state.isConfirming = false
                return apply(state.owners.apps.map(\.id).filter(state.selection.contains), &state)

            case .applyRequested(let ids):
                return apply(ids, &state)

            case .confirmationDismissed:
                state.isConfirming = false
                state.isConfirmingRelaunch = false
                return .none

            case .reportUpdated(let report):
                state.report = report
                return .none

            case .applyFinished:
                state.isRunning = false
                // An ignored request finishes without a result.
                if state.report?.isFinished != true { state.report = nil }
                return state.hosts.isEmpty ? .none : .merge(load(state), scan(&state))

            case .relaunchTapped:
                guard state.isApplying == false else { return .none }
                state.isConfirmingRelaunch = true
                state.relaunchFailed = false
                return .none

            case .relaunchConfirmed:
                // Quitting during a run could leave another app closed.
                guard state.isConfirmingRelaunch, state.isApplying == false, state.hasDraft == false else {
                    return .none
                }
                state.isConfirmingRelaunch = false
                return .run { [client] send in await send(.relaunchResponse(client.relaunchOwnApp())) }

            case .relaunchResponse(let relaunched):
                state.relaunchFailed = relaunched == false
                return .none

            case .openSettingsTapped:
                return .run { [client] _ in await client.openPermissionSettings() }
            }
        }
    }

    private func shown(_ spacing: Int) -> Int {
        MenuBarSpacingLimits.clamped(Double(spacing))
    }

    private func load(_ state: State) -> Effect<Action> {
        let revision = state.saveRevision
        return .run { [client] send in
            await send(.loaded(client.load(), revision: revision))
            await send(.overrideChecked(client.hasStoredOverride()))
        }
    }

    /// One scan at a time: requests made meanwhile are answered by a single scan afterwards.
    private func scan(_ state: inout State) -> Effect<Action> {
        guard state.isScanning == false else {
            state.scanIsQueued = true
            return .none
        }
        state.isScanning = true
        return .run { [client] send in await send(.scanned(client.scan())) }
    }

    private func draft(_ value: Int, _ state: inout State) -> Effect<Action> {
        guard state.isApplying == false, value != state.spacing || state.mustSave else { return .none }
        state.spacing = value
        state.hasDraft = true
        state.saveIsDue = false
        return .run { [clock] send in
            try await clock.sleep(for: .milliseconds(300))
            await send(.saveRequested)
        }
        .cancellable(id: CancelID.debounce, cancelInFlight: true)
    }

    private func saveNow(_ state: State) -> Effect<Action> {
        guard state.hasDraft else { return .none }
        return .concatenate(.cancel(id: CancelID.debounce), .send(.saveRequested))
    }

    /// One save at a time, so that an older value never lands after a newer one.
    private func save(_ state: inout State) -> Effect<Action> {
        guard state.hasDraft else { return startRun(&state) }
        guard state.savingValue == nil else {
            state.saveIsDue = true
            return .none
        }
        if state.isLoaded, state.mustSave == false, state.spacing == state.savedSpacing {
            state.hasDraft = false
            return startRun(&state)
        }
        let value = state.spacing
        state.mustSave = false
        state.savingValue = value
        state.saveRevision += 1
        return .run { [client] send in
            do {
                let saved = try await client.save(value)
                await send(.saveResponse(.success(saved)))
            } catch {
                await send(.saveResponse(.failure(error)))
            }
        }
    }

    private func saved(_ result: Result<MenuBarSpacingValue, any Error>, _ state: inout State) -> Effect<Action> {
        let requested = state.savingValue
        state.savingValue = nil
        let isCurrent = state.spacing == requested
        let next: Effect<Action> = state.saveIsDue && isCurrent == false ? .send(.saveRequested) : .none
        state.saveIsDue = false
        if isCurrent { state.hasDraft = false }

        switch result {
        case .success(let value):
            state.isLoaded = true
            state.saveFailed = false
            state.savedSpacing = value.spacing
            state.ownAppIsPending = value.ownAppIsPending
            if isCurrent { state.spacing = shown(value.spacing) }
            return .merge(
                next,
                isCurrent ? .cancel(id: CancelID.debounce) : .none,
                scan(&state),
                startRun(&state),
                .run { [client] send in await send(.overrideChecked(client.hasStoredOverride())) }
            )
        case .failure:
            // Nothing is quit unless the spacing the user confirmed is in place.
            state.queuedIDs = nil
            guard isCurrent else { return next }
            state.saveFailed = true
            state.spacing = shown(state.savedSpacing)
            // Show what is really stored now.
            return .merge(.cancel(id: CancelID.debounce), load(state))
        }
    }

    private func apply(_ ids: [String], _ state: inout State) -> Effect<Action> {
        guard state.isApplying == false else { return .none }
        let names = Dictionary(state.owners.apps.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let known = ids.filter { names[$0] != nil }
        guard known.isEmpty == false else { return .none }
        state.queuedIDs = known
        state.reportNames = names
        state.report = nil
        state.relaunchFailed = false
        state.isConfirming = false
        state.isConfirmingRelaunch = false
        return state.hasDraft ? saveNow(state) : startRun(&state)
    }

    private func startRun(_ state: inout State) -> Effect<Action> {
        guard let ids = state.queuedIDs, state.hasDraft == false, state.savingValue == nil else { return .none }
        state.queuedIDs = nil
        state.isRunning = true
        state.report = .init(total: ids.count)
        // Not cancellable: the run is followed even after the last host left.
        return .run { [client] send in
            for await report in await client.apply(ids) { await send(.reportUpdated(report)) }
            await send(.applyFinished)
        }
    }
}
