import ComposableArchitecture
import Foundation

public struct OnlyControlGallerySection: Equatable, Identifiable, Sendable {
    public var id: OnlyControlModuleCategory { category }
    public let category: OnlyControlModuleCategory
    public let entries: [OnlyControlCatalogEntry]
}

/// Edit mode for the Controls page: add, remove, reorder and resize modules.
@Reducer
public struct OnlyControlLayoutFeature {
    @ObservableState
    public struct State: Equatable {
        public enum Storage: Equatable, Sendable { case notLoaded, loaded, pendingMigration, unreadable }

        public var layout: OnlyControlLayout
        public var storage: Storage
        public var catalog: [OnlyControlCatalogEntry]
        public var isEditing: Bool
        public var searchQuery: String

        public init(
            layout: OnlyControlLayout = .init(),
            storage: Storage = .notLoaded,
            catalog: [OnlyControlCatalogEntry] = [],
            isEditing: Bool = false,
            searchQuery: String = ""
        ) {
            self.layout = layout
            self.storage = storage
            self.catalog = catalog
            self.isEditing = isEditing
            self.searchQuery = searchQuery
        }

        /// Editing is blocked until the stored layout is loaded, and never allowed over unreadable data.
        public var canEdit: Bool { storage == .loaded }

        /// Edit mode also opens over an unreadable layout, where the gallery offers only "Reset Layout".
        public var canEnterEditMode: Bool { storage == .loaded || storage == .unreadable }

        public var modules: [OnlyControlResolvedModule] { layout.resolved(catalog: catalog) }

        /// Offered catalog entries that are not placed yet, grouped by category and filtered by the search query.
        public var gallery: [OnlyControlGallerySection] {
            let placed = Set(modules.map(\.id))
            let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidates = catalog
                .filter { $0.isOffered && !placed.contains($0.id) }
                .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
            return OnlyControlModuleCategory.allCases.compactMap { category in
                let entries = candidates.filter { $0.kind.category == category }
                return entries.isEmpty ? nil : .init(category: category, entries: entries)
            }
        }
    }

    public enum Action: Equatable {
        case task
        case catalogUpdated([OnlyControlCatalogEntry])
        case editTapped, doneTapped, resetTapped, moveEnded
        case searchQueryChanged(String)
        case addTapped(OnlyControlModuleKind)
        case removeTapped(id: String)
        case moveModules(fromOffsets: IndexSet, toOffset: Int)
        case moveByOne(id: String, forward: Bool)
        case resizeTapped(id: String, size: OnlyControlModuleSize)
        case moduleActivated(OnlyControlModuleKind)
        case delegate(Delegate)

        public enum Delegate: Equatable {
            case openDetails(OnlyControlModuleKind)
            case editingChanged(Bool)
        }
    }

    @Dependency(\.onlyControlLayout) private var storage

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                switch storage.load() {
                case .missing:
                    state.storage = .pendingMigration
                case let .loaded(layout):
                    state.layout = layout
                    state.storage = .loaded
                case .unreadable:
                    state.storage = .unreadable
                }
                return .none

            case let .catalogUpdated(catalog):
                state.catalog = catalog
                switch state.storage {
                case .pendingMigration:
                    state.layout = .migrated(orderWeights: storage.legacyOrderWeights(), catalog: catalog)
                    state.storage = .loaded
                    storage.save(state.layout)
                case .unreadable:
                    // In-memory default only; the stored value is left untouched.
                    state.layout = .migrated(orderWeights: [:], catalog: catalog)
                case .loaded, .notLoaded:
                    break
                }
                return .none

            case .editTapped:
                guard state.canEnterEditMode, !state.isEditing else { return .none }
                state.isEditing = true
                return .send(.delegate(.editingChanged(true)))

            case .doneTapped:
                guard state.isEditing else { return .none }
                state.isEditing = false
                state.searchQuery = ""
                return .send(.delegate(.editingChanged(false)))

            case let .searchQueryChanged(query):
                state.searchQuery = query
                return .none

            case let .addTapped(kind):
                return mutate(&state) { $0.layout.add(kind) }

            case let .removeTapped(id):
                return mutate(&state) { $0.layout.remove(id: id) }

            case let .resizeTapped(id, size):
                return mutate(&state) { $0.layout.resize(id: id, to: size, catalog: $0.catalog) }

            case let .moveByOne(id, forward):
                let displayed = state.modules.map(\.id)
                guard let index = displayed.firstIndex(of: id) else { return .none }
                guard forward ? index + 1 < displayed.count : index > 0 else { return .none }
                // `toOffset` follows `Array.move` semantics: moving forward by one means `index + 2`.
                let target = forward ? index + 2 : index - 1
                return mutate(&state) { $0.layout.move(displayedIDs: displayed, fromOffsets: [index], toOffset: target) }

            case let .moveModules(from, to):
                guard state.canEdit, state.isEditing else { return .none }
                state.layout.move(displayedIDs: state.modules.map(\.id), fromOffsets: from, toOffset: to)
                return .none

            case .moveEnded:
                guard state.canEdit else { return .none }
                storage.save(state.layout)
                return .none

            case .resetTapped:
                // The only path that overwrites an unreadable stored layout.
                state.layout = .migrated(orderWeights: [:], catalog: state.catalog)
                state.storage = .loaded
                storage.save(state.layout)
                return .none

            case let .moduleActivated(kind):
                guard !state.isEditing else { return .none }
                return .send(.delegate(.openDetails(kind)))

            case .delegate:
                return .none
            }
        }
    }

    private func mutate(_ state: inout State, _ change: (inout State) -> Void) -> Effect<Action> {
        guard state.canEdit else { return .none }
        change(&state)
        storage.save(state.layout)
        return .none
    }
}
