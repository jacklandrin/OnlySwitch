import ComposableArchitecture
import Foundation

/// The brightness the user chooses. It hides the values from Home Assistant until they agree with it.
public struct HomeAssistantDraft: Equatable, Sendable {
    /// 0 to 100.
    public var percent: Int
    /// Until the slider is released. After that the draft ends by itself.
    public var isDragging: Bool

    public init(percent: Int, isDragging: Bool) {
        self.percent = percent
        self.isDragging = isDragging
    }
}

/// The one session with Home Assistant, shared by every place that shows it.
///
/// It is connected while it has a host and 30 s longer. Every new connection and every change of the
/// server raises `generation`; updates and command results of an older one are dropped.
@Reducer
public struct HomeAssistantFeature {
    @ObservableState
    public struct State: Equatable {
        /// The server of the connection. `settings` edits it and reports changes through its delegate.
        public internal(set) var server: HomeAssistantServer?
        /// `.notConfigured` without a server, otherwise `.idle` until the connection reports something.
        public internal(set) var phase = HomeAssistantPhase.notConfigured
        /// 0 before the first connection.
        public internal(set) var generation: UInt64 = 0
        /// Stays after the connection is lost. Emptied when the origin changes or the server is removed.
        public internal(set) var home = HomeAssistantHome()
        public internal(set) var hosts: Set<UUID> = []
        public internal(set) var query = ""
        public internal(set) var showsHidden: Bool
        public internal(set) var drafts: [HomeAssistantEntityID: HomeAssistantDraft] = [:]
        /// Entities with a running call. There is at most one call per entity.
        public internal(set) var inFlight: Set<HomeAssistantEntityID> = []
        /// The last failure per entity. Cleared by its next call and by `.replaced`.
        public internal(set) var errors: [HomeAssistantEntityID: HomeAssistantCommandError] = [:]
        /// Raised only when ids, names, areas, devices, control types or hiding change, never by a state.
        public internal(set) var catalogRevision: UInt64 = 0
        /// The entities the tab shows. Entities that Home Assistant does not have (any more) stay in it.
        public internal(set) var selected: Set<HomeAssistantEntityID>
        /// What the settings page lists. Sorting thousands of entities is too slow for every batch of states, so
        /// this follows `catalogRevision`, `selected`, `query` and `showsHidden`. The states in it are old: read
        /// them from `home`.
        public internal(set) var settingsSections: [HomeAssistantSection] = []
        /// What the tab lists: the ticked entities. Follows `catalogRevision` and `selected` only. Its states are
        /// old, too.
        public internal(set) var tabSections: [HomeAssistantSection] = []
        public var settings: HomeAssistantSettingsFeature.State
        /// The stream of a `connect` call is running.
        var isConnectionOpen = false
        /// The newest wish for an entity whose call is still running.
        var queued: [HomeAssistantEntityID: HomeAssistantAction] = [:]
        /// The brightness that was submitted last for a draft.
        var sent: [HomeAssistantEntityID: SentBrightness] = [:]
        /// Entities that got a value less than 150 ms ago.
        var throttled: Set<HomeAssistantEntityID> = []

        public init(
            server: HomeAssistantServer? = nil, showsHidden: Bool = false, selected: Set<HomeAssistantEntityID> = []
        ) {
            self.server = server
            phase = server == nil ? .notConfigured : .idle
            self.showsHidden = showsHidden
            self.selected = selected
            settings = .init(server: server)
        }
    }

    struct SentBrightness: Equatable, Sendable {
        var percent: Int
        /// Home Assistant did not apply it, so releasing the slider sends it again.
        var failed = false
    }

    public enum Action: Equatable, Sendable {
        case appeared(hostID: UUID)
        case disappeared(hostID: UUID)
        /// 30 s after the last host left. Ignored if there is a host again.
        case lingerEnded
        case update(HomeAssistantUpdate)
        /// Does nothing unless `canOperate`. Brightness comes through the two actions below.
        case actionTapped(HomeAssistantEntityID, HomeAssistantAction)
        /// While the slider is dragged, in percent. Sends at most every 150 ms.
        case brightnessChanged(HomeAssistantEntityID, Double)
        /// The slider was released, or did not move for `idleDrag`. The newest value is sent at once, unless it
        /// was sent already.
        case brightnessCommitted(HomeAssistantEntityID)
        /// 150 ms after a value was sent during a drag.
        case throttleEnded(HomeAssistantEntityID)
        /// `releasedDraft` or `reachedDraft` after the slider was released.
        case draftExpired(HomeAssistantEntityID)
        /// `error` is `nil` if Home Assistant confirmed the call.
        case commandFinished(HomeAssistantEntityID, generation: UInt64, error: HomeAssistantCommandError?)
        /// Ticks or unticks an entity on the settings page, also without a connection. Ignored for an entity that
        /// is not in `home`.
        case entitySelectionToggled(HomeAssistantEntityID)
        /// Ticks everything that the group of `settingsSections` lists, or unticks it if all of it is ticked. A
        /// device can have a group in several sections. Ignored for a group that is not listed.
        case groupSelectionToggled(section: HomeAssistantSection.Kind, deviceID: String?)
        /// The search on the settings page.
        case queryChanged(String)
        case showsHiddenChanged(Bool)
        case refreshTapped
        /// The only way out of `.authenticationFailed` and `.failed`, apart from a new server or token.
        case retryTapped
        case settings(HomeAssistantSettingsFeature.Action)
    }

    static let linger = Duration.seconds(30)
    /// The end of a drag may never be reported: for arrow keys, or when the slider is disabled or removed
    /// meanwhile. Without this limit such a draft would hide the values of Home Assistant for good.
    static let idleDrag = Duration.seconds(1)
    /// How long a released draft waits for Home Assistant to report its value.
    static let releasedDraft = Duration.seconds(3)
    /// The same once the value is reported and confirmed. Not zero: states arrive in batches of 250 ms, so an
    /// older one may still be on its way and would make the slider jump.
    static let reachedDraft = Duration.milliseconds(500)

    enum CancelID: Hashable {
        case connection, linger
        case draft(HomeAssistantEntityID)
        case throttle(HomeAssistantEntityID)
    }

    @Dependency(\.homeAssistantClient) var client
    @Dependency(\.homeAssistantSettingsClient) var settingsClient
    @Dependency(\.continuousClock) var clock

    public init() {}

    public var body: some ReducerOf<Self> {
        Scope(state: \.settings, action: \.settings) { HomeAssistantSettingsFeature() }
        Reduce { state, action in
            switch action {
            case let .appeared(hostID):
                state.hosts.insert(hostID)
                return .merge(.cancel(id: CancelID.linger), connectIfWanted(&state))

            case let .disappeared(hostID):
                guard state.hosts.remove(hostID) != nil, state.hosts.isEmpty, state.isConnectionOpen else {
                    return .none
                }
                return .run { [clock] send in
                    try await clock.sleep(for: Self.linger)
                    await send(.lingerEnded)
                }
                .cancellable(id: CancelID.linger, cancelInFlight: true)

            case .lingerEnded:
                guard state.hosts.isEmpty, state.isConnectionOpen else { return .none }
                return disconnect(&state)

            case let .update(update):
                guard update.generation == state.generation else { return .none }
                apply(update.event, to: &state)
                return .none

            case let .actionTapped(id, action):
                return submit(action, for: id, &state)

            case let .brightnessChanged(id, value):
                return brightnessChanged(id, value, &state)

            case let .brightnessCommitted(id):
                return brightnessCommitted(id, &state)

            case let .throttleEnded(id):
                return throttleEnded(id, &state)

            case let .draftExpired(id):
                guard state.drafts[id]?.isDragging == false else { return .none }
                state.removeDraft(id)
                return .none

            case let .commandFinished(id, generation, error):
                return commandFinished(id, generation: generation, error: error, &state)

            case let .entitySelectionToggled(id):
                return entitySelectionToggled(id, &state)

            case let .groupSelectionToggled(section, deviceID):
                return groupSelectionToggled(section: section, deviceID: deviceID, &state)

            case let .queryChanged(query):
                // A text field also reports the same text again.
                guard query != state.query else { return .none }
                state.query = query
                state.updateSettingsSections()
                return .none

            case let .showsHiddenChanged(showsHidden):
                state.showsHidden = showsHidden
                state.updateSettingsSections()
                return .run { [settingsClient] _ in settingsClient.setShowsHidden(showsHidden) }

            case .refreshTapped:
                guard state.isConnectionOpen else { return .none }
                return .run { [client] _ in await client.refresh() }

            case .retryTapped:
                guard state.server != nil else { return .none }
                if state.isConnectionOpen {
                    return .run { [client] _ in await client.retryNow() }
                }
                return connect(&state)

            case let .settings(.delegate(.serverChanged(server))):
                return serverChanged(server, &state)

            case .settings:
                return .none
            }
        }
    }

    // MARK: - Connection

    /// Connects for a host. A failure that only the user can solve stays until Retry, so that opening a
    /// tab never logs in again.
    private func connectIfWanted(_ state: inout State) -> EffectOf<Self> {
        guard state.server != nil, !state.isConnectionOpen, !state.phase.needsUser else { return .none }
        return connect(&state)
    }

    private func connect(_ state: inout State) -> EffectOf<Self> {
        guard let server = state.server else { return .none }
        state.generation += 1
        state.isConnectionOpen = true
        state.phase = .connecting
        state.forgetCommands()
        let generation = state.generation
        return .run { [client] send in
            for await update in client.connect(server, generation) {
                await send(.update(update))
            }
        }
        .cancellable(id: CancelID.connection, cancelInFlight: true)
    }

    private func disconnect(_ state: inout State) -> EffectOf<Self> {
        state.isConnectionOpen = false
        state.forgetCommands()
        if !state.phase.needsUser {
            state.phase = state.server == nil ? .notConfigured : .idle
        }
        return .cancel(id: CancelID.connection)
    }

    private func serverChanged(_ server: HomeAssistantServer?, _ state: inout State) -> EffectOf<Self> {
        let isOtherOrigin = server?.origin != state.server?.origin
        state.server = server
        state.generation += 1
        state.forgetCommands()
        // Only after the removal succeeded. Another address or token keeps the selection.
        if server == nil, !state.selected.isEmpty {
            state.selected = []
            settingsClient.setSelectedEntities([])
        }
        if isOtherOrigin {
            state.home = HomeAssistantHome()
            state.catalogChanged()
        }
        state.phase = server == nil ? .notConfigured : .idle
        state.isConnectionOpen = false
        let next = server != nil && !state.hosts.isEmpty ? connect(&state) : .cancel(id: CancelID.connection)
        return .merge(.cancel(id: CancelID.linger), next)
    }

    // MARK: - Updates

    private func apply(_ event: HomeAssistantUpdate.Event, to state: inout State) {
        switch event {
        case let .phase(phase):
            state.phase = phase
            if phase != .connected {
                // Nothing that has not been sent yet is sent later.
                state.drafts = [:]
                state.sent = [:]
                state.queued = [:]
            }

        case let .registry(registry):
            guard registry.devices != state.home.devices || registry.areas != state.home.areas else { return }
            state.home.devices = registry.devices
            state.home.areas = registry.areas
            state.catalogChanged()

        case let .replaced(entities):
            let previous = state.home.entities
            let next = Dictionary(entities.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
            state.home.entities = next
            if previous.count != next.count || next.values.contains(where: { !$0.isListed(like: previous[$0.id]) }) {
                state.catalogChanged()
            }
            state.errors = [:]
            for id in previous.keys where next[id] == nil { state.forget(id) }
            for id in next.keys { state.settleDraft(id) }

        case let .changed(entities, removed):
            var isCatalogChanged = false
            for id in removed {
                if state.home.entities.removeValue(forKey: id) != nil { isCatalogChanged = true }
                state.forget(id)
            }
            for entity in entities {
                if !entity.isListed(like: state.home.entities[entity.id]) { isCatalogChanged = true }
                state.home.entities[entity.id] = entity
                state.settleDraft(entity.id)
            }
            if isCatalogChanged { state.catalogChanged() }
        }
    }
}

extension HomeAssistantPhase {
    /// Only Retry, a new token or a new address leave it.
    var needsUser: Bool {
        switch self {
        case .authenticationFailed, .failed: true
        default: false
        }
    }
}

extension HomeAssistantFeature.State {
    fileprivate mutating func catalogChanged() {
        catalogRevision += 1
        updateSettingsSections()
        updateTabSections()
    }

    mutating func updateSettingsSections() {
        settingsSections = home.sections(query: query, showsHidden: showsHidden, selected: selected)
    }

    /// Apart from the settings list, so that a search does not make the tab render again.
    mutating func updateTabSections() {
        tabSections = home.sections(of: selected)
    }
}

private extension HomeAssistantEntity {
    /// Whether lists of entities look the same for both: names, places, controls and hiding, but not states.
    func isListed(like other: HomeAssistantEntity?) -> Bool {
        guard let other else { return false }
        return name == other.name && areaID == other.areaID && deviceID == other.deviceID
            && control == other.control && isHiddenByDefault == other.isHiddenByDefault
    }
}
