import ComposableArchitecture
import Foundation

/// Asks before something is remembered, and shows what is, to forget it. Everything shown is the user's own words.
@Reducer
public struct ScreenGuideMemoryFeature {
    public enum Stage: Equatable, Sendable {
        case proposed(String)
        case saving(String)
        case saved(String)
        case refused(ScreenGuideMemory.Problem)
        case list([ScreenGuideMemory])
    }

    @ObservableState
    public struct State: Equatable, Sendable {
        public var stage: Stage
        public var isLocalOnly = false
        /// False for a moment after something to click appears, so an earlier click cannot answer it.
        public var isArmed = false
        /// Something could not be moved to the Trash.
        public var hasFailed = false

        public init(_ stage: Stage) { self.stage = stage }

        /// There is something to click.
        var isWaiting: Bool {
            switch stage {
            case .proposed, .list: true
            case .saving, .saved, .refused: false
            }
        }
        var isProposed: Bool { if case .proposed = stage { true } else { false } }
    }

    @CasePathable
    public enum Action: Equatable, Sendable {
        case appeared
        case armed
        case localOnlyToggled(Bool)
        case confirmTapped
        /// The user said yes.
        case agreed
        case declineTapped
        case saved(ScreenGuideMemory.Problem?)
        case forgetTapped(ScreenGuideMemory.ID)
        case forgotten(ScreenGuideMemory.ID, Bool)
    }

    enum CancelID { case arm }

    @Dependency(\.continuousClock) var clock
    @Dependency(\.screenGuideMemory) var memory

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .appeared:
                guard state.isWaiting else { return .none }
                state.isArmed = false
                return .run { [clock] send in
                    try await clock.sleep(for: ScreenGuideFeature.armDelay)
                    await send(.armed)
                }
                .cancellable(id: CancelID.arm, cancelInFlight: true)

            case .armed:
                state.isArmed = state.isWaiting
                return .none

            case let .localOnlyToggled(isLocalOnly):
                guard state.isProposed else { return .none }
                state.isLocalOnly = isLocalOnly
                return .none

            case .confirmTapped:
                return state.isArmed ? save(&state) : .none

            case .agreed:
                return save(&state)

            case .declineTapped:
                // The parent removes it.
                return .none

            case let .saved(problem):
                guard case let .saving(text) = state.stage else { return .none }
                state.stage = problem.map(Stage.refused) ?? .saved(text)
                return .none

            case let .forgetTapped(id):
                guard case let .list(memories) = state.stage, state.isArmed, memories.contains(where: { $0.id == id }) else { return .none }
                // The next row moves under the pointer, where a second click must not count.
                state.isArmed = false
                state.hasFailed = false
                return .merge(.cancel(id: CancelID.arm), .run { [memory] send in await send(.forgotten(id, await memory.delete(id))) })

            case let .forgotten(id, isDeleted):
                guard case let .list(memories) = state.stage else { return .none }
                state.hasFailed = !isDeleted
                if isDeleted { state.stage = .list(memories.filter { $0.id != id }) }
                return .send(.appeared)
            }
        }
    }

    private func save(_ state: inout State) -> Effect<Action> {
        guard case let .proposed(text) = state.stage else { return .none }
        state.stage = .saving(text)
        state.isArmed = false
        let new = ScreenGuideMemory(text: text, isLocalOnly: state.isLocalOnly)
        return .run { [memory] send in
            guard memory.isOn() else { return await send(.saved(.turnedOff)) }
            let known = await memory.load()
            // Saying it twice changes nothing.
            if known.contains(where: { $0.text == new.text && $0.isLocalOnly == new.isLocalOnly }) { return await send(.saved(nil)) }
            if let problem = ScreenGuideMemory.problem(with: text, count: known.count) { return await send(.saved(problem)) }
            await send(.saved(await memory.save(new) ? nil : .notWritten))
        }
    }

    /// For words the user wants to have remembered.
    static func proposal(_ text: String, isOn: Bool) -> State {
        if !isOn { return State(.refused(.turnedOff)) }
        return State(ScreenGuideMemory.problem(with: text, count: 0).map(Stage.refused) ?? .proposed(text))
    }

    /// `sent` are those the model saw, with its numbers. The text is always the whole question, never the model's.
    static func state(
        for request: ScreenGuideMemoryRequest, question: String, sent: [ScreenGuideMemory], all: [ScreenGuideMemory]
    ) -> State {
        switch request.kind {
        case .save: return proposal(question, isOn: true)
        case .list: return State(.list(all))
        case .forget:
            let meant = request.ids.compactMap { sent.indices.contains($0 - 1) ? sent[$0 - 1].id : nil }
            let found = all.filter { meant.contains($0.id) }
            return State(.list(found.isEmpty ? all : found))
        }
    }
}

public extension ScreenGuideMemory.Problem {
    var messageKey: String {
        switch self {
        case .secret: "Screen Guide Memory Secret"
        case .tooLong: "Screen Guide Memory Too Long"
        case .tooMany: "Screen Guide Memory Too Many"
        case .turnedOff: "Screen Guide Memory Off"
        case .notWritten: "Screen Guide Memory Failed"
        case .notDeleted: "Screen Guide Memory Not Deleted"
        }
    }
}

public extension ScreenGuideMemoryFeature.State {
    /// For VoiceOver, with everything that is on screen before Confirm.
    var announcement: String? {
        func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
        if hasFailed { return text(ScreenGuideMemory.Problem.notDeleted.messageKey) }
        return switch stage {
        case let .proposed(words): text("Screen Guide Memory Ask") + " " + words
        case .saving: nil
        case .saved: text("Screen Guide Memory Saved")
        case let .refused(problem): text(problem.messageKey)
        case let .list(memories):
            memories.isEmpty ? text("Screen Guide Memory Empty") : ([text("Screen Guide Memory List")] + memories.map(\.text)).joined(separator: ". ")
        }
    }
}
