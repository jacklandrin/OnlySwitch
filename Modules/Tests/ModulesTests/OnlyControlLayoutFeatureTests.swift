import ComposableArchitecture
import Foundation
import Testing
@testable import OnlyControl

@MainActor
struct OnlyControlLayoutFeatureTests {
    private let darkMode = OnlyControlCatalogEntry(kind: .control(.init(unit: .builtIn, id: "2")), title: "Dark Mode",
                                                   symbolName: nil, iconData: nil, legacyOrderKey: "switch-2", defaultWeight: 1)
    private let mute = OnlyControlCatalogEntry(kind: .control(.init(unit: .builtIn, id: "8")), title: "Mute",
                                               symbolName: nil, iconData: nil, legacyOrderKey: "switch-8", defaultWeight: 0)
    private let cpu = OnlyControlCatalogEntry(kind: .systemStatus(.cpu), title: "CPU", symbolName: "cpu",
                                              iconData: nil, legacyOrderKey: nil, defaultWeight: 0)

    // MARK: Loading and migration

    @Test func storedLayoutLoadsOnTask() async {
        let stored = OnlyControlLayout(entries: [.init(id: "status.cpu", size: .large)])
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(load: { .loaded(stored) }, save: { _ in Issue.record("loading must not save") })
        }
        await store.send(.task) {
            $0.layout = stored
            $0.storage = .loaded
        }
        await store.send(.catalogUpdated([cpu])) { $0.catalog = [self.cpu] }
    }

    @Test func missingLayoutMigratesOnFirstCatalogAndSaves() async {
        let saved = LockIsolated<[OnlyControlLayout]>([])
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(load: { .missing }, save: { layout in saved.withValue { $0.append(layout) } },
                                         legacyOrderWeights: { ["switch-2": 0, "switch-8": 1] })
        }
        await store.send(.task) { $0.storage = .pendingMigration }
        await store.send(.catalogUpdated([mute, darkMode, cpu])) {
            $0.catalog = [self.mute, self.darkMode, self.cpu]
            $0.layout = OnlyControlLayout(entries: [.init(id: "control.switch.2", size: .small), .init(id: "control.switch.8", size: .small)])
            $0.storage = .loaded
        }
        #expect(saved.value == [OnlyControlLayout(entries: [.init(id: "control.switch.2", size: .small), .init(id: "control.switch.8", size: .small)])])
        // Later catalogs do not migrate or save again.
        await store.send(.catalogUpdated([mute])) { $0.catalog = [self.mute] }
        #expect(saved.value.count == 1)
    }

    @Test func catalogBeforeTaskDoesNotMigrate() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(save: { _ in Issue.record("must not save before the layout is loaded") })
        }
        await store.send(.catalogUpdated([mute])) { $0.catalog = [self.mute] }
        #expect(store.state.canEdit == false)
    }

    @Test func unreadableLayoutIsNeverSavedAndOnlyOffersReset() async {
        let saved = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(load: { .unreadable }, save: { _ in saved.withValue { $0 += 1 } },
                                         legacyOrderWeights: { ["switch-2": 0, "switch-8": 1] })
        }
        await store.send(.task) { $0.storage = .unreadable }
        // The in-memory default ignores legacy weights and is rebuilt for every catalog.
        await store.send(.catalogUpdated([mute, darkMode])) {
            $0.catalog = [self.mute, self.darkMode]
            $0.layout = OnlyControlLayout(entries: [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)])
        }
        // Edit mode opens so the gallery can offer "Reset Layout", but nothing else changes the layout.
        await store.send(.editTapped) { $0.isEditing = true }
        await store.receive(.delegate(.editingChanged(true)))
        await store.send(.addTapped(.systemStatus(.cpu)))
        await store.send(.removeTapped(id: "control.switch.8"))
        await store.send(.resizeTapped(id: "control.switch.8", size: .large))
        await store.send(.moveByOne(id: "control.switch.8", forward: true))
        await store.send(.moveModules(fromOffsets: [1], toOffset: 0))
        await store.send(.moveEnded)
        #expect(saved.value == 0)
        #expect(store.state.canEdit == false)
    }

    @Test func resetOverwritesUnreadableOnlyOnExplicitTap() async {
        let saved = LockIsolated<[OnlyControlLayout]>([])
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .unreadable, catalog: [mute])) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.onlyControlLayout = .init(save: { layout in saved.withValue { $0.append(layout) } },
                                         legacyOrderWeights: { Issue.record("reset must not use legacy weights"); return [:] })
        }
        await store.send(.resetTapped) {
            $0.layout = OnlyControlLayout(entries: [.init(id: "control.switch.8", size: .small)])
            $0.storage = .loaded
        }
        #expect(saved.value == [OnlyControlLayout(entries: [.init(id: "control.switch.8", size: .small)])])
        #expect(store.state.canEdit)
    }

    @Test func resetFromLoadedRestoresDefaultsAndClearsRemovals() async {
        let saved = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "status.cpu", size: .large)], removedIDs: ["control.switch.8"]),
            storage: .loaded, catalog: [mute, cpu])) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.onlyControlLayout = .init(save: { _ in saved.withValue { $0 += 1 } })
        }
        await store.send(.resetTapped) {
            $0.layout = OnlyControlLayout(entries: [.init(id: "control.switch.8", size: .small)])
        }
        #expect(saved.value == 1)
    }

    // MARK: Editing

    @Test func editingAddRemoveResizeSaveImmediately() async {
        let saved = LockIsolated<[OnlyControlLayout]>([])
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded, catalog: [mute, cpu])) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.onlyControlLayout = .init(save: { layout in saved.withValue { $0.append(layout) } })
        }
        await store.send(.editTapped) { $0.isEditing = true }
        await store.receive(.delegate(.editingChanged(true)))
        await store.send(.addTapped(.systemStatus(.cpu))) { $0.layout.entries = [.init(id: "status.cpu", size: .small)] }
        #expect(saved.value.last == OnlyControlLayout(entries: [.init(id: "status.cpu", size: .small)]))
        await store.send(.resizeTapped(id: "status.cpu", size: .large)) { $0.layout.entries = [.init(id: "status.cpu", size: .large)] }
        await store.send(.removeTapped(id: "control.switch.8")) {
            $0.layout.removedIDs = ["control.switch.8"]
        }
        #expect(saved.value.count == 3)
        #expect(saved.value.last == store.state.layout)
        await store.send(.doneTapped) { $0.isEditing = false }
        await store.receive(.delegate(.editingChanged(false)))
    }

    @Test func editTappedTwiceSendsOneDelegate() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded)) { OnlyControlLayoutFeature() }
        await store.send(.editTapped) { $0.isEditing = true }
        await store.receive(.delegate(.editingChanged(true)))
        await store.send(.editTapped)
    }

    @Test func doneOutsideEditModeIsIgnored() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded)) { OnlyControlLayoutFeature() }
        await store.send(.doneTapped)
    }

    @Test func doneClearsTheSearch() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded, isEditing: true)) { OnlyControlLayoutFeature() }
        await store.send(.searchQueryChanged("cp")) { $0.searchQuery = "cp" }
        await store.send(.doneTapped) {
            $0.isEditing = false
            $0.searchQuery = ""
        }
        await store.receive(.delegate(.editingChanged(false)))
    }

    @Test func invalidResizeDoesNotChangeTheLayout() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "status.cpu", size: .small)]), storage: .loaded, catalog: [cpu], isEditing: true)) {
            OnlyControlLayoutFeature()
        }
        await store.send(.resizeTapped(id: "status.cpu", size: .banner))
    }

    @Test func dragMovesSaveOnlyWhenTheDragEnds() async {
        let saved = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)]),
            storage: .loaded, catalog: [mute, darkMode], isEditing: true)) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.onlyControlLayout = .init(save: { _ in saved.withValue { $0 += 1 } })
        }
        await store.send(.moveModules(fromOffsets: [1], toOffset: 0)) {
            $0.layout.entries = [.init(id: "control.switch.2", size: .small), .init(id: "control.switch.8", size: .small)]
        }
        #expect(saved.value == 0)
        await store.send(.moveEnded)
        #expect(saved.value == 1)
    }

    @Test func dragMovesAreIgnoredOutsideEditMode() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)]),
            storage: .loaded, catalog: [mute, darkMode])) {
            OnlyControlLayoutFeature()
        }
        await store.send(.moveModules(fromOffsets: [1], toOffset: 0))
    }

    @Test func moveByOneSupportsAccessibilityReordering() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)]),
            storage: .loaded, catalog: [mute, darkMode], isEditing: true)) { OnlyControlLayoutFeature() }
        await store.send(.moveByOne(id: "control.switch.8", forward: true)) {
            $0.layout.entries = [.init(id: "control.switch.2", size: .small), .init(id: "control.switch.8", size: .small)]
        }
        await store.send(.moveByOne(id: "control.switch.8", forward: true)) // already last: no change
        await store.send(.moveByOne(id: "control.switch.8", forward: false)) {
            $0.layout.entries = [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)]
        }
        await store.send(.moveByOne(id: "control.switch.8", forward: false)) // already first: no change
        await store.send(.moveByOne(id: "control.switch.404", forward: true)) // not displayed: no change
    }

    @Test func moveByOneMaterializesAutoAppendedModules() async {
        let saved = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "status.cpu", size: .wide)]),
            storage: .loaded, catalog: [cpu, mute], isEditing: true)) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.onlyControlLayout = .init(save: { _ in saved.withValue { $0 += 1 } })
        }
        await store.send(.moveByOne(id: "control.switch.8", forward: false)) {
            $0.layout.entries = [.init(id: "control.switch.8", size: .small), .init(id: "status.cpu", size: .wide)]
        }
        #expect(saved.value == 1)
    }

    // MARK: Derived state

    @Test func modulesAreTheResolvedLayout() {
        let state = OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "status.cpu", size: .wide)], removedIDs: ["control.switch.2"]),
            storage: .loaded, catalog: [mute, darkMode, cpu])
        #expect(state.modules.map(\.id) == ["status.cpu", "control.switch.8"])
        #expect(state.modules == state.layout.resolved(catalog: state.catalog))
    }

    @Test func galleryShowsOnlyUnplacedEntriesFilteredBySearch() {
        var state = OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "control.switch.8", size: .small)]),
            storage: .loaded, catalog: [mute, darkMode, cpu])
        state.layout.removedIDs = ["control.switch.2"]
        #expect(state.gallery.flatMap(\.entries).map(\.id) == ["control.switch.2", "status.cpu"])
        #expect(state.gallery.map(\.category) == [.controls, .systemStatus])
        state.searchQuery = "cp"
        #expect(state.gallery.map(\.category) == [.systemStatus])
        state.searchQuery = "  DARK "
        #expect(state.gallery.flatMap(\.entries).map(\.id) == ["control.switch.2"])
        state.searchQuery = "zzz"
        #expect(state.gallery.isEmpty)
    }

    @Test func galleryGroupsInCategoryOrderRegardlessOfCatalogOrder() {
        let brightness = OnlyControlCatalogEntry(kind: .brightness, title: "Brightness", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0)
        let claude = OnlyControlCatalogEntry(kind: .agentUsage(.claude), title: "Claude Usage", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0)
        let state = OnlyControlLayoutFeature.State(storage: .loaded, catalog: [cpu, claude, brightness])
        #expect(state.gallery.map(\.category) == [.display, .agentUsage, .systemStatus])
    }

    @Test func editModeOpensWhenLoadedOrUnreadable() {
        #expect(OnlyControlLayoutFeature.State(storage: .loaded).canEnterEditMode)
        #expect(OnlyControlLayoutFeature.State(storage: .unreadable).canEnterEditMode)
        #expect(!OnlyControlLayoutFeature.State(storage: .notLoaded).canEnterEditMode)
        #expect(!OnlyControlLayoutFeature.State(storage: .pendingMigration).canEnterEditMode)
    }

    @Test func canEditOnlyWhenLoaded() {
        #expect(OnlyControlLayoutFeature.State(storage: .loaded).canEdit)
        #expect(!OnlyControlLayoutFeature.State(storage: .notLoaded).canEdit)
        #expect(!OnlyControlLayoutFeature.State(storage: .pendingMigration).canEdit)
        #expect(!OnlyControlLayoutFeature.State(storage: .unreadable).canEdit)
    }

    // MARK: Activation

    @Test func activationOpensDetailsOnlyOutsideEditMode() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded)) { OnlyControlLayoutFeature() }
        await store.send(.moduleActivated(.brightness))
        await store.receive(.delegate(.openDetails(.brightness)))
        await store.send(.editTapped) { $0.isEditing = true }
        await store.receive(.delegate(.editingChanged(true)))
        await store.send(.moduleActivated(.brightness)) // ignored while editing
    }

    // MARK: Modules that are not offered

    @Test func aModuleThatIsNotOfferedStaysUntilItIsRemoved() async {
        func entry(_ id: String, isOffered: Bool) -> OnlyControlCatalogEntry {
            .init(kind: .homeAssistant(entityID: id), title: id, symbolName: nil, iconData: nil, legacyOrderKey: nil,
                  defaultWeight: 0, isOffered: isOffered)
        }
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "ha.switch.ticked", size: .small), .init(id: "ha.switch.unticked", size: .small)]),
            storage: .loaded,
            catalog: [entry("switch.ticked", isOffered: true), entry("switch.unticked", isOffered: false)], isEditing: true)) {
            OnlyControlLayoutFeature()
        }
        #expect(store.state.modules.map(\.id) == ["ha.switch.ticked", "ha.switch.unticked"])
        #expect(store.state.gallery.isEmpty)
        // The catalog is not rebuilt by a removal, so the gallery itself must leave it out.
        await store.send(.removeTapped(id: "ha.switch.unticked")) { $0.layout.entries.removeLast() }
        #expect(store.state.gallery.isEmpty)
        await store.send(.removeTapped(id: "ha.switch.ticked")) { $0.layout.entries = [] }
        #expect(store.state.gallery.flatMap(\.entries).map(\.id) == ["ha.switch.ticked"])
        store.exhaustivity = .off
        await store.send(.searchQueryChanged("switch"))
        #expect(store.state.gallery.flatMap(\.entries).map(\.id) == ["ha.switch.ticked"])
    }
}
