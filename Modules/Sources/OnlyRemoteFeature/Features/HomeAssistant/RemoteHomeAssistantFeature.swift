import ComposableArchitecture
import Foundation
import RemoteCore

/// The Home Assistant devices of the Mac. The Mac relays everything; the phone stores nothing of it.
/// It subscribes only while the root asks for a scope, and Plus gates every command.
///
/// Subscriptions and commands leave one after the other, in their order. A newer value of a drag replaces the
/// one of the same entity that still waits. What timed out before it left is never sent.
@Reducer
struct RemoteHomeAssistantFeature {
    struct Draft: Equatable, Sendable {
        /// 0 to 100.
        var percent: Int
        var isDragging: Bool
    }

    /// Something for the Mac.
    enum Message: Equatable, Sendable {
        case subscription(RemoteHomeAssistantSubscription)
        case command(RemoteHomeAssistantCommand)
    }

    @ObservableState
    struct State: Equatable {
        var selectedMacID: UUID?
        var connectionState: DashboardFeature.ConnectionState = .idle
        /// OnlyRemote Plus lets the user operate devices; without it their state is still shown.
        var isEntitled = false
        /// What the visible page needs, set by the root. `.none` while nothing shows Home Assistant.
        var scope = RemoteHomeAssistantScope.none
        /// The newest one. Snapshots of any other are ignored. `nil` while nothing is subscribed.
        var subscription: RemoteHomeAssistantSubscription?
        /// The last accepted one. Kept while the page is hidden and until the first of a new subscription.
        var snapshot: RemoteHomeAssistantSnapshot?
        /// The scope `snapshot` was made for.
        var snapshotScope: RemoteHomeAssistantScope?
        /// The Mac is older than protocol 1.16.
        var isUpgradeRequired = false
        /// What a slider shows instead of the value of the Mac, by entity id.
        var drafts: [String: Draft] = [:]
        /// The entity of every command without a result. Values of a running drag are not in it.
        var pending: [UUID: String] = [:]
        /// Why the newest command of an entity failed, until the next one.
        var failures: [String: RemoteHomeAssistantCommandResult.Failure] = [:]
        var searchQuery = ""
        var collapsedSections: Set<RemoteHomeAssistantSection.ID> = []
        /// What waits to leave, in its order.
        var outbox: [Message] = []
        /// What is leaving now. Nothing else leaves until it has.
        var sending: Message?
        /// The value each running drag sent less than `throttle` ago.
        var throttled: [String: Int] = [:]
    }

    enum Action: Equatable {
        case scopeChanged(RemoteHomeAssistantScope)
        case entitlementChanged(Bool)
        case connectionEvent(RemoteConnectionEvent)
        /// For everything but the slider.
        case actionTapped(entityID: String, RemoteHomeAssistantCommand.Action)
        /// 0...100.
        case brightnessChanged(entityID: String, percent: Double)
        case brightnessCommitted(entityID: String)
        case searchQueryChanged(String)
        case sectionToggled(RemoteHomeAssistantSection.ID)
        // Sent by effects. The tests do not depend on these.
        case sendFinished(RemoteProtocolError?)
        case commandTimedOut(UUID)
        case throttleEnded(String)
        case draftExpired(String)
        case delegate(Delegate)

        enum Delegate: Equatable { case plusRequired }
    }

    /// The least time between two values of a drag.
    static let throttle: Duration = .milliseconds(150)
    /// A drag without a change for this long ends by itself, as on the Mac.
    static let idleDrag: Duration = .seconds(1)
    /// How long a released value waits for the Mac to report it.
    static let draftTimeout: Duration = .seconds(3)
    /// The same once the Mac reported and confirmed the value. Not zero: an older state may still be on its way.
    static let reachedDraftTimeout: Duration = .milliseconds(500)
    /// Counted from the tap. After it a command is unconfirmed.
    static let commandTimeout: Duration = .seconds(10)

    /// For the root: nothing that waits for one Mac may reach another.
    static var cancelPendingCommands: Effect<Action> { .cancel(id: CancelID.all) }

    /// Every effect also carries `all`.
    enum CancelID: Hashable, Sendable {
        case all, send
        case timeout(UUID)
        case throttle(String), idleDrag(String), draft(String)
    }

    @Dependency(\.remoteConnection) var connection
    @Dependency(\.continuousClock) var clock
    @Dependency(\.uuid) var uuid

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .delegate:
                return .none

            case let .scopeChanged(scope):
                return changeScope(to: scope, state: &state)

            case let .entitlementChanged(isEntitled):
                state.isEntitled = isEntitled
                return isEntitled ? .none : holdBackCommands(state: &state)

            case let .connectionEvent(event):
                return handle(event, state: &state)

            case let .actionTapped(entityID, action):
                guard state.canOperate(entityID), let control = state.entity(entityID)?.control,
                      control.accepts(action) else { return .none }
                guard state.isEntitled else { return .send(.delegate(.plusRequired)) }
                return submit(action, for: entityID, state: &state)

            case let .brightnessChanged(entityID, percent):
                return drag(entityID, to: percent, state: &state)

            case let .brightnessCommitted(entityID):
                return endDrag(entityID, state: &state)

            case let .throttleEnded(entityID):
                let sent = state.throttled.removeValue(forKey: entityID)
                guard let draft = state.drafts[entityID], draft.isDragging, draft.percent != sent else { return .none }
                return sendDragValue(draft.percent, for: entityID, state: &state)

            case let .draftExpired(entityID):
                if state.drafts[entityID]?.isDragging == false { state.drafts[entityID] = nil }
                return .none

            case let .commandTimedOut(requestID):
                return finish(requestID, failure: .unconfirmed, state: &state)

            case let .sendFinished(error):
                return finishSending(error, state: &state)

            case let .searchQueryChanged(query):
                state.searchQuery = query
                return .none

            case let .sectionToggled(id):
                if state.collapsedSections.remove(id) == nil { state.collapsedSections.insert(id) }
                return .none
            }
        }
    }

    private func changeScope(to scope: RemoteHomeAssistantScope, state: inout State) -> Effect<Action> {
        // The Mac may have been updated while nothing listened, so it is asked again.
        if state.scope.isEmpty, scope.isEmpty == false { state.isUpgradeRequired = false }
        state.scope = scope
        guard scope.isEmpty else { return subscribe(&state) }

        let drags = discardDrafts(state: &state)
        guard state.subscription != nil else { return drags }
        state.subscription = nil
        guard state.connectionState == .authenticated else { return drags }
        return .merge(drags, enqueue(.subscription(.init(id: uuid(), scope: .none)), state: &state))
    }

    /// A new subscription for every scope and every connection. Sends nothing while one fits.
    private func subscribe(_ state: inout State) -> Effect<Action> {
        guard state.scope.isEmpty == false, state.selectedMacID != nil, state.connectionState == .authenticated,
              state.isUpgradeRequired == false, state.subscription?.scope != state.scope else { return .none }
        let subscription = RemoteHomeAssistantSubscription(id: uuid(), scope: state.scope)
        state.subscription = subscription
        return enqueue(.subscription(subscription), state: &state)
    }

    private func handle(_ event: RemoteConnectionEvent, state: inout State) -> Effect<Action> {
        switch event {
        case let .authenticated(id):
            guard id == state.selectedMacID else { return .none }
            state.connectionState = .authenticated
            return subscribe(&state)
        case let .connecting(id), let .sessionStarted(id, _):
            guard id == state.selectedMacID else {
                // There is one connection. After pairing it can belong to a Mac that is not selected yet.
                guard case .sessionStarted = event else { return .none }
                return disconnect(.offline(nil), state: &state)
            }
            return disconnect(.connecting, state: &state)
        case let .offline(id, reason):
            guard id == state.selectedMacID else { return .none }
            return disconnect(.offline(reason), state: &state)
        case let .revoked(id):
            guard id == state.selectedMacID else { return .none }
            return disconnect(.revoked, state: &state)
        case let .homeAssistant(id, snapshot):
            guard id == state.selectedMacID, let subscription = state.subscription,
                  snapshot.subscriptionID == subscription.id else { return .none }
            state.snapshot = snapshot
            state.snapshotScope = subscription.scope
            return reconcileDrafts(state: &state)
        case let .homeAssistantResult(id, result):
            guard id == state.selectedMacID else { return .none }
            return finish(result.requestID, failure: result.failure, state: &state)
        case .persistenceRestored, .catalog, .catalogInvalidated, .statusSnapshot, .status, .action, .soundMixer,
             .systemMonitor, .brightness, .menuBarSpacing, .trackpad, .screenshots, .aphroditeLibraryChanged, .skywalkVoice:
            return .none
        }
    }

    private func disconnect(_ connectionState: DashboardFeature.ConnectionState, state: inout State) -> Effect<Action> {
        state.connectionState = connectionState
        state.forgetConnection()
        return Self.cancelPendingCommands
    }
}

extension RemoteHomeAssistantFeature.State {
    /// Whether the root must forward connection events: something is shown, or a result is still expected.
    var needsConnectionEvents: Bool { scope.isEmpty == false || pending.isEmpty == false }

    /// Something is shown on a connected Mac, but it was not asked for it yet.
    var needsSubscription: Bool {
        scope.isEmpty == false && subscription == nil && selectedMacID != nil
            && connectionState == .authenticated && isUpgradeRequired == false
    }

    func entity(_ id: String) -> RemoteHomeAssistantEntity? { snapshot?.entities.first { $0.id == id } }

    /// Connected, known, not read-only, and the Mac accepts a command for it now.
    func canOperate(_ entityID: String) -> Bool {
        entity(entityID).map(canOperate) ?? false
    }

    func canOperate(_ entity: RemoteHomeAssistantEntity) -> Bool {
        connectionState == .authenticated && isUpgradeRequired == false && snapshot?.status == .connected
            && entity.canOperate && entity.control != .readOnly
    }

    /// What belongs to one connection. Commands without a result may have worked.
    mutating func forgetConnection() {
        for entityID in pending.values { failures[entityID] = .unconfirmed }
        pending = [:]
        subscription = nil
        snapshot = nil
        snapshotScope = nil
        isUpgradeRequired = false
        drafts = [:]
        outbox = []
        sending = nil
        throttled = [:]
    }

    /// Forgets everything that belongs to one Mac.
    mutating func clearLiveData() {
        var fresh = Self()
        fresh.selectedMacID = selectedMacID
        fresh.connectionState = connectionState
        fresh.isEntitled = isEntitled
        fresh.scope = scope
        self = fresh
    }
}

private extension RemoteHomeAssistantEntity.Control {
    /// Whether a tap may send `action`. The brightness of a light comes only from its slider.
    func accepts(_ action: RemoteHomeAssistantCommand.Action) -> Bool {
        switch (self, action) {
        case (.toggle, .turnOn), (.toggle, .turnOff), (.dimmableLight, .turnOn), (.dimmableLight, .turnOff),
             (.run, .run), (.press, .press):
            true
        default:
            false
        }
    }
}
