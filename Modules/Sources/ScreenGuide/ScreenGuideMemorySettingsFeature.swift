import ComposableArchitecture
import Foundation

/// The list of memories in Settings.
@Reducer
public struct ScreenGuideMemorySettingsFeature {
    @ObservableState
    public struct State: Equatable {
        public var isOn = false
        public var memories: [ScreenGuideMemory] = []
        /// The one being written or changed.
        public var draft: ScreenGuideMemory?
        public var problem: ScreenGuideMemory.Problem?
        public var canSave: Bool { draft.map { !$0.text.allSatisfy(\.isWhitespace) } ?? false }

        public init() {}
    }

    public enum Action: BindableAction, Equatable {
        case binding(BindingAction<State>)
        case load
        case loaded([ScreenGuideMemory])
        case toggled(Bool)
        case addTapped
        case editTapped(ScreenGuideMemory.ID)
        case saveTapped
        case saved(Bool)
        case deleteTapped(ScreenGuideMemory.ID)
        case deleted(Bool)
        case showFolderTapped
    }

    enum CancelID { case load }

    @Dependency(\.screenGuideMemory) var memory

    public init() {}

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.draft):
                state.problem = nil
                return .none
            case .binding:
                return .none
            case .load:
                state.isOn = memory.isOn()
                return .run { [memory] send in await send(.loaded(await memory.load())) }.cancellable(id: CancelID.load, cancelInFlight: true)
            case let .loaded(memories):
                state.memories = memories
                return .none
            case let .toggled(isOn):
                memory.setIsOn(isOn)
                state.isOn = isOn
                return .none
            case .addTapped:
                state.problem = nil
                state.draft = ScreenGuideMemory(text: "")
                return .none
            case let .editTapped(id):
                state.problem = nil
                state.draft = state.memories.first { $0.id == id }
                return .none
            case .saveTapped:
                guard var draft = state.draft, state.canSave else { return .none }
                draft.text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
                state.problem = ScreenGuideMemory.problem(with: [draft.text, draft.app ?? ""].joined(separator: " ").trimmingCharacters(in: .whitespaces), count: draft.id.isEmpty ? state.memories.count : 0)
                guard state.problem == nil else { return .none }
                return .run { [memory, draft] send in await send(.saved(await memory.save(draft))) }
            case let .saved(isSaved):
                guard isSaved else {
                    state.problem = .notWritten
                    return .none
                }
                state.draft = nil
                return .send(.load)
            case let .deleteTapped(id):
                state.problem = nil
                return .run { [memory] send in await send(.deleted(await memory.delete(id))) }
            case let .deleted(isDeleted):
                state.problem = isDeleted ? nil : .notDeleted
                return .send(.load)
            case .showFolderTapped:
                return .run { [memory] _ in await memory.showFolder() }
            }
        }
    }
}
