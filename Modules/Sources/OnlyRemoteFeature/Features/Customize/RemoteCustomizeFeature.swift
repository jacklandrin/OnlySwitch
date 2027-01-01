import ComposableArchitecture
import Foundation
import RemoteCore

/// The Customize page: a per-Mac grid of controls and sliders placed from the other tabs.
/// It owns only the arrangement; operating a module is delegated to the tab that owns its behavior.
@Reducer
struct RemoteCustomizeFeature {
    static let freeControlLimit = 12

    @ObservableState
    struct State: Equatable {
        enum Storage: Equatable, Sendable { case notLoaded, loaded, unreadable }

        /// The page has appeared; from then on the root forwards selected-Mac changes.
        var isActive = false
        var macID: UUID?
        var layout: MacCustomizeLayout?
        var storage: Storage = .notLoaded
        var loadGeneration: UInt64 = 0
        /// Ephemeral access synchronized by the root before child actions run.
        var isEntitled = false
        var isEditing = false
        var isGalleryPresented = false
        var searchQuery = ""
        /// What the gallery offers; the root refreshes it from the live tabs while the gallery is open.
        var catalog = RemoteCustomizeCatalog.empty
        var saveFailed = false

        /// Never true over unreadable data: only "Reset Layout" may replace it.
        var canEdit: Bool { storage == .loaded && layout != nil }

        var modules: [RemoteCustomizeModule] { layout?.modules ?? [] }

        var containsPlusModules: Bool { modules.contains { $0.kind.plusFeature != nil } }

        var placedControlIDs: Set<RemoteControlID> {
            Set(modules.compactMap { module in
                if case let .control(id) = module.kind { return id }
                return nil
            })
        }

        /// From stored entries, not live data: app and display modules resolve only once streaming runs.
        var demandsSoundMixer: Bool {
            isGalleryPresented || modules.contains { $0.kind.category == .soundMixer }
        }

        var demandsBrightness: Bool {
            isGalleryPresented || modules.contains { $0.kind.category == .brightness }
        }

        /// Not while the gallery is open: it offers the module without data, and the stream makes the
        /// Mac look for apps.
        var demandsMenuBarSpacing: Bool {
            modules.contains { $0.kind.category == .menuBarSpacing }
        }

        /// Status and usage modules need live data only once placed; the gallery offers them without it.
        var demandsSystemMonitor: Bool {
            modules.contains { $0.kind.category == .systemStatus }
        }

        var demandsCodexUsage: Bool {
            modules.contains { $0.kind == .agentUsage(.codex) }
        }

        var demandsClaudeUsage: Bool {
            modules.contains { $0.kind == .agentUsage(.claude) }
        }

        /// The entities of the placed Home Assistant modules, in display order.
        var placedHomeAssistantIDs: [String] {
            var seen = Set<String>()
            return modules.compactMap { module in
                guard case let .homeAssistant(entityID) = module.kind, seen.insert(entityID).inserted else { return nil }
                return entityID
            }
        }

        var gallerySections: [RemoteCustomizeGallerySection] {
            catalog.sections(excluding: Set(layout?.entries.map(\.id) ?? []), query: searchQuery)
        }
    }

    enum LoadResult: Equatable, Sendable {
        case loaded(MacCustomizeLayout)
        case missing(seed: MacCustomizeLayout)
        case unreadable
    }

    enum Action: Equatable {
        case task
        case selectedMacChanged(UUID?)
        case layoutLoaded(UInt64, UUID, LoadResult)
        case saveFinished(macID: UUID, succeeded: Bool)
        case longPressRecognized
        case backgroundTapped
        case editTapped
        case doneTapped
        case addButtonTapped
        case galleryDismissed
        case resetTapped
        case moveEnded
        case searchQueryChanged(String)
        case addTapped(RemoteCustomizeCatalogItem)
        case removeTapped(id: String)
        case resizeTapped(id: String, size: RemoteCustomizeModuleSize)
        case moveModules(fromOffsets: IndexSet, toOffset: Int)
        case moveByOne(id: String, forward: Bool)
        case moduleOperated(RemoteCustomizeOperation)
        case delegate(Delegate)

        enum Delegate: Equatable {
            case operate(RemoteCustomizeOperation)
            case plusRequired(macID: UUID)
        }
    }

    @Dependency(\.remotePersistence) var persistence
    enum CancelID: Hashable { case load, save(UUID) }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                state.isActive = true
                return .none

            case let .selectedMacChanged(macID):
                guard macID != state.macID else { return .none }
                state.macID = macID
                state.loadGeneration &+= 1
                state.layout = nil
                state.storage = .notLoaded
                state.isEditing = false
                state.isGalleryPresented = false
                state.searchQuery = ""
                state.catalog = .empty
                state.saveFailed = false
                guard let macID else { return .cancel(id: CancelID.load) }
                return load(macID: macID, generation: state.loadGeneration)

            case let .layoutLoaded(generation, macID, result):
                guard generation == state.loadGeneration, macID == state.macID else { return .none }
                return applyLoad(result, macID: macID, state: &state)

            case let .saveFinished(macID, succeeded):
                guard macID == state.macID else { return .none }
                state.saveFailed = succeeded == false
                return .none

            case .editTapped, .longPressRecognized:
                guard state.canEdit else { return .none }
                state.isEditing = true
                return .none

            case .doneTapped, .backgroundTapped:
                state.isEditing = false
                state.isGalleryPresented = false
                state.searchQuery = ""
                return .none

            case .addButtonTapped:
                guard state.canEdit else { return .none }
                state.isEditing = true
                state.isGalleryPresented = true
                return .none

            case .galleryDismissed:
                state.isGalleryPresented = false
                state.searchQuery = ""
                return .none

            case let .searchQueryChanged(query):
                state.searchQuery = query
                return .none

            case let .addTapped(item):
                guard state.canEdit, let layout = state.layout,
                      layout.entries.contains(where: { $0.id == item.kind.persistentID }) == false
                else { return .none }
                guard state.isEntitled || state.modules.count < Self.freeControlLimit else {
                    return .send(.delegate(.plusRequired(macID: layout.macID)))
                }
                return mutate(&state) { $0.add(item.kind, title: item.title) }

            case let .removeTapped(id):
                return mutate(&state) { $0.remove(id: id) }

            case let .resizeTapped(id, size):
                return mutate(&state) { $0.resize(id: id, to: size) }

            case let .moveByOne(id, forward):
                return mutate(&state) { $0.moveByOne(id: id, forward: forward) }

            case let .moveModules(source, destination):
                guard state.canEdit, state.isEditing else { return .none }
                state.layout?.move(fromOffsets: source, toOffset: destination)
                return .none

            case .moveEnded:
                guard state.canEdit, let layout = state.layout else { return .none }
                return save(layout)

            case .resetTapped:
                // The only path that overwrites an unreadable stored layout.
                guard state.storage == .unreadable, let macID = state.macID else { return .none }
                let layout = MacCustomizeLayout(macID: macID)
                state.layout = layout
                state.storage = .loaded
                return save(layout)

            case let .moduleOperated(operation):
                // The edit chrome absorbs taps; this guards drags and accessibility paths too.
                guard state.isEditing == false else { return .none }
                return .send(.delegate(.operate(operation)))

            case .delegate:
                return .none
            }
        }
    }
}
