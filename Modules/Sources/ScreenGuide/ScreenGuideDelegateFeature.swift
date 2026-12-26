import ComposableArchitecture
import Extensions
import Foundation
import os

/// Shows a task for a coding agent in full, to be read and changed. A click on its button is the only way to create one.
@Reducer
public struct ScreenGuideDelegateFeature {
    public enum Stage: Equatable, Sendable {
        /// The text can be changed already.
        case loading
        case editing
        case creating
        case created
        /// It may have been created. Trying again could start a second agent.
        case uncertain
        /// Nothing was created, and the text is gone because the Mac was locked meanwhile.
        case dropped
    }

    @ObservableState
    public struct State: Equatable, Sendable {
        public internal(set) var stage = Stage.loading
        /// Everything the agent gets.
        public internal(set) var text: String
        public let title: String
        public internal(set) var projects: [ScreenGuideDelegateProject] = []
        public internal(set) var agents: [ScreenGuideDelegateAgent] = []
        public internal(set) var projectID: String?
        public internal(set) var agentID: String?
        public internal(set) var problem: ScreenGuideDelegateFailure?
        /// False for a moment after it appears, so an earlier click cannot create anything.
        public internal(set) var isArmed = false
        /// The user has worked on it.
        var isTouched = false
        /// Projects and agents are being read.
        var isReading = false
        /// The Mac was locked while it was being created.
        var isForgotten = false
        /// The user has gone to Orca to look.
        var isChecked = false
        let draft: ScreenGuideDelegateDraft
        /// The user's own words.
        let messages: [String]

        init(_ draft: ScreenGuideDelegateDraft, messages: [String]) {
            self.draft = draft
            self.messages = messages
            title = draft.title
            text = ScreenGuideDelegateText.compose(draft, messages: messages)
        }

        /// Someone else may be there when the Mac is unlocked. Only what came of it is told.
        mutating func forget() {
            isForgotten = true
            text = ""
        }

        /// It waits for the user.
        public var isWaiting: Bool { stage == .loading || stage == .editing }
        /// Counted like the limit.
        public var length: Int { text.unicodeScalars.count }
        public var isTooLong: Bool { length > ScreenGuideDelegateText.limit }
        /// An agent may be at work without the user knowing. A new question does not take that away.
        var isUnclear: Bool { stage == .uncertain && !isChecked }
        public var canCreate: Bool {
            stage == .editing && isArmed && projectID != nil && agentID != nil && ScreenGuideDelegateText.isSendable(text)
        }
    }

    @CasePathable
    public enum Action: Equatable, Sendable {
        case appeared
        case armed
        case targetsLoaded(Result<ScreenGuideDelegateTargets, ScreenGuideDelegateFailure>)
        case textChanged(String)
        case projectSelected(String)
        case agentSelected(String)
        case createTapped
        /// Nil for success.
        case finished(ScreenGuideDelegateFailure?)
        case openOrcaTapped
        case reloadTapped
        case declineTapped
    }

    enum CancelID { case arm, load }
    /// Orca needs a moment to start.
    static let startChecks = 15
    static let startInterval: Duration = .seconds(2)

    @Dependency(\.continuousClock) var clock
    @Dependency(\.screenGuideDelegate) var delegate
    @Dependency(\.uuid) var uuid

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .appeared:
                guard state.isWaiting else { return .none }
                // Orca may be starting, which a second reading would interrupt.
                return .merge(arm(&state), state.stage == .loading && !state.isReading ? load(&state) : .none)

            case .armed:
                state.isArmed = state.isWaiting
                return .none

            case let .targetsLoaded(result):
                guard state.stage == .loading else { return .none }
                state.stage = .editing
                state.isReading = false
                switch result {
                case let .success(targets):
                    state.problem = nil
                    state.projects = targets.projects
                    state.agents = targets.agents
                    // What the user has chosen stays.
                    if !targets.projects.contains(where: { $0.id == state.projectID }) {
                        state.projectID = ScreenGuideDelegateText.project(for: state.draft, messages: state.messages, among: targets.projects)?.id
                    }
                    if !targets.agents.contains(where: { $0.id == state.agentID }) {
                        state.agentID = targets.agents.first(where: \.isDefault)?.id
                    }
                case let .failure(failure):
                    state.problem = failure
                }
                // The project may be another one now.
                return arm(&state)

            case let .textChanged(text):
                guard state.isWaiting, text != state.text else { return .none }
                // What the user pasted may hold characters nobody can see.
                state.text = ScreenGuideDelegateText.clean(text)
                state.isTouched = true
                return .none

            case let .projectSelected(id):
                guard state.stage == .editing, state.projects.contains(where: { $0.id == id }) else { return .none }
                state.projectID = id
                state.isTouched = true
                return .none

            case let .agentSelected(id):
                guard state.stage == .editing, state.agents.contains(where: { $0.id == id }) else { return .none }
                state.agentID = id
                state.isTouched = true
                return .none

            case .createTapped:
                guard state.canCreate, let projectID = state.projectID, let agentID = state.agentID else { return .none }
                // Turned off meanwhile.
                guard delegate.isOn() else { return .send(.declineTapped) }
                state.stage = .creating
                state.isArmed = false
                state.problem = nil
                let order = ScreenGuideDelegateOrder(
                    name: ScreenGuideDelegateText.worktreeName(state.title, id: uuid()), text: state.text, projectID: projectID, agentID: agentID
                )
                return .run { [delegate] send in
                    // Not cancelled with the panel: ended halfway, nobody would know what was created.
                    let failure = await Task { await delegate.create(order) }.value
                    let result = failure.map { "\($0)" } ?? "created"
                    Logger.screenGuide.notice("Delegate: \(result, privacy: .public)")
                    await send(.finished(failure))
                }

            case let .finished(failure):
                guard state.stage == .creating else { return .none }
                switch failure {
                case nil: state.stage = .created
                case .unknown: state.stage = .uncertain
                case .notInstalled, .notRunning, .refused, .needsSetup:
                    state.problem = failure
                    guard !state.isForgotten else {
                        state.stage = .dropped
                        return .none
                    }
                    state.stage = .editing
                    return arm(&state)
                }
                return .none

            case .openOrcaTapped:
                guard state.problem == .notRunning, state.stage == .editing else {
                    state.isChecked = true
                    return .run { [delegate] _ in await delegate.openOrca() }
                }
                state.stage = .loading
                state.isReading = true
                state.problem = nil
                return .run { [clock, delegate] send in
                    await delegate.openOrca()
                    for _ in 0..<Self.startChecks {
                        try await clock.sleep(for: Self.startInterval)
                        let result = await delegate.targets()
                        if result != .failure(.notRunning) { return await send(.targetsLoaded(result)) }
                    }
                    await send(.targetsLoaded(.failure(.notRunning)))
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)

            case .reloadTapped:
                guard state.stage == .editing, state.projects.isEmpty || state.agents.isEmpty else { return .none }
                state.stage = .loading
                state.problem = nil
                return load(&state)

            case .declineTapped:
                // The parent removes it.
                return .none
            }
        }
    }

    private func arm(_ state: inout State) -> Effect<Action> {
        state.isArmed = false
        return .run { [clock] send in
            try await clock.sleep(for: ScreenGuideFeature.armDelay)
            await send(.armed)
        }
        .cancellable(id: CancelID.arm, cancelInFlight: true)
    }

    private func load(_ state: inout State) -> Effect<Action> {
        state.isReading = true
        return .run { [delegate] send in await send(.targetsLoaded(await delegate.targets())) }
            .cancellable(id: CancelID.load, cancelInFlight: true)
    }
}
