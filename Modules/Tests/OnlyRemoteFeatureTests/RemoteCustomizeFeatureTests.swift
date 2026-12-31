import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteCustomizeFeatureTests {
    private let mac = UUID(uuidString: "00000000-0000-0000-0000-000000000401")!
    private let other = UUID(uuidString: "00000000-0000-0000-0000-000000000402")!
    private struct LoadFailure: Error {}

    private let systemVolumeItem = RemoteCustomizeCatalogItem(
        kind: .systemVolume, title: "System Volume", icon: .systemSymbol("speaker.wave.2.fill")
    )
    private let builtInDisplayItem = RemoteCustomizeCatalogItem(
        kind: .brightness(displayID: 1), title: "Built-in Retina Display", icon: .systemSymbol("laptopcomputer")
    )

    private func loadedState(_ entries: [MacCustomizeLayout.Entry]) -> RemoteCustomizeFeature.State {
        var state = RemoteCustomizeFeature.State()
        state.isActive = true
        state.macID = mac
        state.loadGeneration = 1
        state.layout = MacCustomizeLayout(macID: mac, entries: entries)
        state.storage = .loaded
        return state
    }

    // MARK: Loading

    @Test func activatingThenSelectingAMacLoadsItsStoredLayout() async {
        let stored = MacCustomizeLayout(macID: mac, entries: [.init(id: "mixer.system", size: .wide)])
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in stored }
        }
        await store.send(.task) { $0.isActive = true }
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 1
        }
        await store.receive(.layoutLoaded(1, mac, .loaded(stored))) {
            $0.layout = stored
            $0.storage = .loaded
        }
        #expect(store.state.canEdit)
        await store.send(.selectedMacChanged(mac))   // same Mac: nothing reloads
    }

    @Test func missingLayoutIsSeededFromTheControlsTabAndSaved() async {
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let dashboard = MacDashboardLayout(macID: mac, selectedControlIDs: [.darkMode], order: [.darkMode])
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in nil }
            $0.remotePersistence.loadLayout = { _ in dashboard }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        let seed = MacCustomizeLayout(macID: mac, entries: [.init(id: "control.builtIn.2", size: .small)])
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 1
        }
        await store.receive(.layoutLoaded(1, mac, .missing(seed: seed))) {
            $0.layout = seed
            $0.storage = .loaded
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        #expect(saved.value == [seed])
    }

    @Test func unreadableControlsDataDoesNotCreateOrSaveANewSeed() async {
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in nil }
            $0.remotePersistence.loadLayout = { _ in throw LoadFailure() }
            $0.remotePersistence.loadCatalog = { _ in throw LoadFailure() }
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        let empty = MacCustomizeLayout(macID: mac)
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 1
        }
        await store.receive(.layoutLoaded(1, mac, .unreadable)) {
            $0.layout = empty
            $0.storage = .unreadable
        }
        #expect(saved.value.isEmpty)
        #expect(store.state.canEdit == false)
    }

    @Test func seedingHappensOnceBecauseTheSeedIsSaved() async throws {
        let persistence = RemotePersistenceClient.inMemory()
        try await persistence.saveLayout(.init(macID: mac, selectedControlIDs: [.darkMode], order: [.darkMode]))
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence = persistence
        }
        let seed = MacCustomizeLayout(macID: mac, entries: [.init(id: "control.builtIn.2", size: .small)])
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 1
        }
        await store.receive(.layoutLoaded(1, mac, .missing(seed: seed))) {
            $0.layout = seed
            $0.storage = .loaded
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))

        // The Controls tab changes later; Customize keeps its own arrangement.
        try await persistence.saveLayout(.init(macID: mac, selectedControlIDs: [.mute], order: [.mute]))
        await store.send(.selectedMacChanged(nil)) {
            $0.macID = nil
            $0.loadGeneration = 2
            $0.layout = nil
            $0.storage = .notLoaded
        }
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 3
        }
        await store.receive(.layoutLoaded(3, mac, .loaded(seed))) {
            $0.layout = seed
            $0.storage = .loaded
        }
        #expect(try await persistence.loadCustomizeLayout(mac) == seed)
    }

    // MARK: Unreadable data

    @Test func unreadableLayoutIsNeverOverwrittenUntilReset() async {
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in throw LoadFailure() }
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 1
        }
        await store.receive(.layoutLoaded(1, mac, .unreadable)) {
            $0.layout = MacCustomizeLayout(macID: self.mac)
            $0.storage = .unreadable
        }
        #expect(store.state.canEdit == false)
        await store.send(.editTapped)
        await store.send(.addButtonTapped)
        await store.send(.addTapped(systemVolumeItem))
        await store.send(.removeTapped(id: "mixer.system"))
        await store.send(.resizeTapped(id: "mixer.system", size: .banner))
        await store.send(.moveByOne(id: "mixer.system", forward: true))
        await store.send(.moveModules(fromOffsets: [0], toOffset: 1))
        await store.send(.moveEnded)
        #expect(saved.value.isEmpty)

        await store.send(.resetTapped) { $0.storage = .loaded }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        #expect(saved.value == [MacCustomizeLayout(macID: mac)])
        #expect(store.state.canEdit)
    }

    @Test func storedNewerLayoutSurvivesEditAttemptsUntilAnExplicitReset() async throws {
        let persistence = RemotePersistenceClient.inMemory()
        let future = MacCustomizeLayout(
            macID: mac,
            version: MacCustomizeLayout.currentVersion + 1,
            entries: [.init(id: "widget.clock", size: .small), .init(id: "mixer.system", size: .wide)]
        )
        try await persistence.saveCustomizeLayout(future)
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence = persistence
        }
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 1
        }
        await store.receive(.layoutLoaded(1, mac, .loaded(future))) {
            $0.layout = MacCustomizeLayout(macID: self.mac)
            $0.storage = .unreadable
        }
        await store.send(.addTapped(builtInDisplayItem))
        await store.send(.moveEnded)
        #expect(try await persistence.loadCustomizeLayout(mac) == future)

        await store.send(.resetTapped) { $0.storage = .loaded }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        #expect(try await persistence.loadCustomizeLayout(mac) == MacCustomizeLayout(macID: mac))
    }

    @Test func newerLayoutVersionIsTreatedAsUnreadable() async {
        let future = MacCustomizeLayout(macID: mac, version: MacCustomizeLayout.currentVersion + 1, entries: [.init(id: "mixer.system", size: .wide)])
        var state = RemoteCustomizeFeature.State()
        state.macID = mac
        state.loadGeneration = 1
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
        await store.send(.layoutLoaded(1, mac, .loaded(future))) {
            $0.layout = MacCustomizeLayout(macID: self.mac)
            $0.storage = .unreadable
        }
    }

    @Test func resetDoesNothingWhenTheLayoutIsReadable() async {
        let store = TestStore(initialState: loadedState([.init(id: "mixer.system", size: .wide)])) { RemoteCustomizeFeature() }
        await store.send(.resetTapped)
    }

    // MARK: Editing

    @Test func longPressEntersEditingWithoutOperatingOrSavingTheLayout() async {
        let state = loadedState([.init(id: "control.builtIn.2", size: .small)])
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() }

        await store.send(.longPressRecognized) { $0.isEditing = true }
        await store.send(.longPressRecognized)   // Holding again is idempotent.
        await store.send(.moduleOperated(.controlTapped(.darkMode)))
        await store.send(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40)))
        #expect(store.state.layout == state.layout)

        await store.send(.backgroundTapped) { $0.isEditing = false }
        await store.send(.moduleOperated(.controlTapped(.darkMode)))
        await store.receive(.delegate(.operate(.controlTapped(.darkMode))))
    }

    @Test func longPressRequiresAReadableLoadedLayout() async {
        var loading = RemoteCustomizeFeature.State()
        loading.macID = mac
        var unreadable = loadedState([])
        unreadable.storage = .unreadable
        var missingLayout = loadedState([])
        missingLayout.layout = nil

        for state in [RemoteCustomizeFeature.State(), loading, unreadable, missingLayout] {
            let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
            await store.send(.longPressRecognized)
            #expect(store.state.canEdit == false)
            #expect(store.state.isEditing == false)
        }
    }

    @Test func backgroundExitClearsTransientEditingStateWithoutSaving() async {
        var state = loadedState([.init(id: "mixer.system", size: .wide)])
        state.isEditing = true
        state.isGalleryPresented = true
        state.searchQuery = "volume"
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() }

        // The view does not send this from a presented sheet; explicit exit still cleans up fully.
        await store.send(.backgroundTapped) {
            $0.isEditing = false
            $0.isGalleryPresented = false
            $0.searchQuery = ""
        }
        await store.send(.backgroundTapped)
        #expect(store.state.layout == state.layout)
    }

    @Test func backgroundTapOutsideEditingDoesNotChangeThePage() async {
        for state in [RemoteCustomizeFeature.State(), loadedState([])] {
            let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
            await store.send(.backgroundTapped)
        }
    }

    @Test func editingAddsPlusModulesWithoutAskingForASubscription() async {
        let store = TestStore(initialState: loadedState([])) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        await store.send(.addButtonTapped) {
            $0.isEditing = true
            $0.isGalleryPresented = true
        }
        await store.send(.addTapped(builtInDisplayItem)) {
            $0.layout?.entries = [.init(id: "brightness.1", size: .wide, title: "Built-in Retina Display")]
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        await store.send(.addTapped(systemVolumeItem)) {
            $0.layout?.entries.append(.init(id: "mixer.system", size: .wide, title: "System Volume"))
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        await store.send(.addTapped(systemVolumeItem))   // already placed: no change, no save
        await store.send(.searchQueryChanged("mu")) { $0.searchQuery = "mu" }
        await store.send(.galleryDismissed) {
            $0.isGalleryPresented = false
            $0.searchQuery = ""
        }
        await store.send(.doneTapped) { $0.isEditing = false }
    }

    @Test func doneClosesTheGalleryAndClearsTheSearch() async {
        var state = loadedState([])
        state.isEditing = true
        state.isGalleryPresented = true
        state.searchQuery = "dark"
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
        await store.send(.doneTapped) {
            $0.isEditing = false
            $0.isGalleryPresented = false
            $0.searchQuery = ""
        }
    }

    @Test func editingNeedsALoadedLayout() async {
        var state = RemoteCustomizeFeature.State()
        state.macID = mac
        state.loadGeneration = 1
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
        await store.send(.editTapped)
        await store.send(.addButtonTapped)
        #expect(store.state.canEdit == false)
    }

    @Test func removeResizeAndMoveByOneSaveEachChange() async {
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: loadedState([
            .init(id: "control.builtIn.2", size: .small),
            .init(id: "mixer.system", size: .wide),
        ])) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        await store.send(.resizeTapped(id: "mixer.system", size: .banner)) {
            $0.layout?.entries[1].size = .banner
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        await store.send(.resizeTapped(id: "mixer.system", size: .small))     // not allowed: no change, no save
        await store.send(.moveByOne(id: "mixer.system", forward: false)) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .banner), .init(id: "control.builtIn.2", size: .small)]
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        await store.send(.moveByOne(id: "mixer.system", forward: false))      // already first: no save
        await store.send(.removeTapped(id: "control.builtIn.2")) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .banner)]
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        #expect(saved.value.count == 3)
        #expect(saved.value.last == MacCustomizeLayout(macID: mac, entries: [.init(id: "mixer.system", size: .banner)]))
    }

    @Test func editsKeepUnknownAndUnavailableEntries() async {
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let entries: [MacCustomizeLayout.Entry] = [
            .init(id: "control.builtIn.512", size: .small, title: "AirPods"),
            .init(id: "widget.clock", size: .small),
            .init(id: "mixer.app.com.spotify.client", size: .wide, title: "Spotify"),
            .init(id: "brightness.7", size: .wide, title: "Studio Display"),
        ]
        let store = TestStore(initialState: loadedState(entries)) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        // No catalog or live data: every known entry is still shown, with its saved title.
        #expect(store.state.catalog == .empty)
        #expect(store.state.modules.map(\.id) == ["control.builtIn.512", "mixer.app.com.spotify.client", "brightness.7"])

        await store.send(.addTapped(systemVolumeItem)) {
            $0.layout?.entries.append(.init(id: "mixer.system", size: .wide, title: "System Volume"))
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        await store.send(.moveByOne(id: "mixer.system", forward: false)) {
            $0.layout?.entries = [
                .init(id: "control.builtIn.512", size: .small, title: "AirPods"),
                .init(id: "mixer.app.com.spotify.client", size: .wide, title: "Spotify"),
                .init(id: "mixer.system", size: .wide, title: "System Volume"),
                .init(id: "brightness.7", size: .wide, title: "Studio Display"),
                .init(id: "widget.clock", size: .small),
            ]
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        #expect(saved.value.last?.entries.map(\.id).contains("widget.clock") == true)
    }

    @Test func dragReorderSavesOnlyWhenTheDragEnds() async {
        var state = loadedState([.init(id: "control.builtIn.2", size: .small), .init(id: "mixer.system", size: .wide)])
        state.isEditing = true
        let saved = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in saved.withValue { $0 += 1 } }
        }
        await store.send(.moveModules(fromOffsets: [1], toOffset: 0)) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .wide), .init(id: "control.builtIn.2", size: .small)]
        }
        #expect(saved.value == 0)
        await store.send(.moveEnded)
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        #expect(saved.value == 1)
    }

    @Test func dragReorderIsIgnoredOutsideEditMode() async {
        let store = TestStore(initialState: loadedState([
            .init(id: "control.builtIn.2", size: .small), .init(id: "mixer.system", size: .wide),
        ])) { RemoteCustomizeFeature() }
        await store.send(.moveModules(fromOffsets: [1], toOffset: 0))
    }

    @Test func saveFailureIsReportedAndClearedByTheNextSave() async {
        struct SaveFailure: Error {}
        let fails = LockIsolated(true)
        let store = TestStore(initialState: loadedState([])) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in if fails.value { throw SaveFailure() } }
        }
        await store.send(.addTapped(systemVolumeItem)) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .wide, title: "System Volume")]
        }
        await store.receive(.saveFinished(macID: mac, succeeded: false)) { $0.saveFailed = true }
        fails.setValue(false)
        await store.send(.removeTapped(id: "mixer.system")) { $0.layout?.entries = [] }
        await store.receive(.saveFinished(macID: mac, succeeded: true)) { $0.saveFailed = false }
    }

    @Test func lateSaveFailureForThePreviousMacIsNotShownOnTheNewMac() async {
        struct SaveFailure: Error {}
        let release = AsyncStream.makeStream(of: Void.self)
        let otherLayout = MacCustomizeLayout(macID: other, entries: [.init(id: "brightness.1", size: .wide)])
        let store = TestStore(initialState: loadedState([])) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in
                for await _ in release.stream { break }
                throw SaveFailure()
            }
            $0.remotePersistence.loadCustomizeLayout = { _ in otherLayout }
        }
        await store.send(.addTapped(systemVolumeItem)) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .wide, title: "System Volume")]
        }
        // The save for `mac` is still in flight when the user switches to `other`.
        await store.send(.selectedMacChanged(other)) {
            $0.macID = self.other
            $0.loadGeneration = 2
            $0.layout = nil
            $0.storage = .notLoaded
        }
        await store.receive(.layoutLoaded(2, other, .loaded(otherLayout))) {
            $0.layout = otherLayout
            $0.storage = .loaded
        }
        release.continuation.yield()
        // Exhaustive: the stale failure belongs to `mac`, so `other` shows no error.
        await store.receive(.saveFinished(macID: mac, succeeded: false))
        #expect(store.state.saveFailed == false)
    }

    @Test func saveForThePreviousMacStillCompletesAfterASaveForTheNewMacStarts() async {
        let release = AsyncStream.makeStream(of: Void.self)
        let saved = LockIsolated<[UUID]>([])
        let otherLayout = MacCustomizeLayout(macID: other, entries: [])
        let store = TestStore(initialState: loadedState([])) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in
                if layout.macID == self.mac {
                    for await _ in release.stream { break }
                }
                saved.withValue { $0.append(layout.macID) }
            }
            $0.remotePersistence.loadCustomizeLayout = { _ in otherLayout }
        }
        await store.send(.addTapped(systemVolumeItem)) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .wide, title: "System Volume")]
        }
        await store.send(.selectedMacChanged(other)) {
            $0.macID = self.other
            $0.loadGeneration = 2
            $0.layout = nil
            $0.storage = .notLoaded
        }
        await store.receive(.layoutLoaded(2, other, .loaded(otherLayout))) {
            $0.layout = otherLayout
            $0.storage = .loaded
        }
        // A save for the new Mac must not cancel the previous Mac's pending save.
        await store.send(.addTapped(systemVolumeItem)) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .wide, title: "System Volume")]
        }
        await store.receive(.saveFinished(macID: other, succeeded: true))
        release.continuation.yield()
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        #expect(Set(saved.value) == [mac, other])
    }

    @Test func lateSaveSuccessForThePreviousMacKeepsTheNewMacsError() async {
        var state = loadedState([])
        state.macID = other
        state.layout = MacCustomizeLayout(macID: other)
        state.saveFailed = true
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
        await store.send(.saveFinished(macID: mac, succeeded: true))
        #expect(store.state.saveFailed)
    }

    @Test func saveFailureThatArrivesLateForTheCurrentMacIsStillShown() async {
        struct SaveFailure: Error {}
        let release = AsyncStream.makeStream(of: Void.self)
        let store = TestStore(initialState: loadedState([])) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in
                for await _ in release.stream { break }
                throw SaveFailure()
            }
        }
        await store.send(.addTapped(systemVolumeItem)) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .wide, title: "System Volume")]
        }
        await store.send(.editTapped) { $0.isEditing = true }
        release.continuation.yield()
        await store.receive(.saveFinished(macID: mac, succeeded: false)) { $0.saveFailed = true }
    }

    // MARK: Operating

    @Test func operatingAModuleIsForwardedOnlyOutsideEditMode() async {
        let store = TestStore(initialState: loadedState([.init(id: "mixer.system", size: .wide)])) { RemoteCustomizeFeature() }
        let operation = RemoteCustomizeOperation.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40)
        await store.send(.moduleOperated(operation))
        await store.receive(.delegate(.operate(operation)))
        await store.send(.editTapped) { $0.isEditing = true }
        await store.send(.moduleOperated(.controlTapped(.darkMode)))   // absorbed while arranging
        await store.send(.moduleOperated(.brightnessChanged(displayID: 1, level: 0.5)))
        await store.send(.moduleOperated(.menuBarSpacingChanged(6)))
        await store.send(.moduleOperated(.muteToggled(appID: "com.apple.Music")))
    }

    @Test func refreshingUsageIsForwardedOnlyOutsideEditMode() async {
        let store = TestStore(initialState: loadedState([.init(id: "usage.codex", size: .wide)])) { RemoteCustomizeFeature() }
        await store.send(.moduleOperated(.agentUsageRefreshTapped(.codex)))
        await store.receive(.delegate(.operate(.agentUsageRefreshTapped(.codex))))
        await store.send(.editTapped) { $0.isEditing = true }
        await store.send(.moduleOperated(.agentUsageRefreshTapped(.codex)))   // absorbed while arranging
    }

    @Test func mediaCommandsAreForwardedOnlyOutsideEditMode() async {
        let store = TestStore(initialState: loadedState([.init(id: "control.builtIn.8192", size: .wide)])) { RemoteCustomizeFeature() }
        await store.send(.moduleOperated(.mediaCommand(.radioPlayer, .playPause)))
        await store.receive(.delegate(.operate(.mediaCommand(.radioPlayer, .playPause))))
        await store.send(.editTapped) { $0.isEditing = true }
        await store.send(.moduleOperated(.mediaCommand(.radioPlayer, .next)))   // absorbed while arranging
    }

    // MARK: Selection

    @Test func switchingMacsDropsTheOldLayoutAndIgnoresLateLoads() async {
        var state = loadedState([.init(id: "mixer.system", size: .wide)])
        state.isEditing = true
        state.isGalleryPresented = true
        state.searchQuery = "x"
        state.saveFailed = true
        state.catalog = RemoteCustomizeCatalog(items: [systemVolumeItem])
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in try await Task.never() }
        }
        await store.send(.selectedMacChanged(other)) {
            $0.macID = self.other
            $0.loadGeneration = 2
            $0.layout = nil
            $0.storage = .notLoaded
            $0.isEditing = false
            $0.isGalleryPresented = false
            $0.searchQuery = ""
            $0.catalog = .empty
            $0.saveFailed = false
        }
        await store.send(.layoutLoaded(1, mac, .loaded(MacCustomizeLayout(macID: mac))))   // stale: ignored
        await store.send(.layoutLoaded(2, mac, .loaded(MacCustomizeLayout(macID: mac))))   // wrong Mac: ignored
        await store.send(.selectedMacChanged(nil)) {
            $0.macID = nil
            $0.loadGeneration = 3
        }
    }

    // MARK: Derived state

    @Test func demandFollowsStoredModulesAndTheOpenGallery() {
        var state = loadedState([.init(id: "control.builtIn.2", size: .small), .init(id: "mixer.app.com.apple.Music", size: .wide)])
        #expect(state.demandsSoundMixer)
        #expect(state.demandsBrightness == false)
        #expect(state.placedControlIDs == [.darkMode])
        state.layout?.entries = [.init(id: "brightness.3", size: .wide)]
        #expect(state.demandsSoundMixer == false)
        #expect(state.demandsBrightness)
        state.layout?.entries = []
        #expect(state.demandsSoundMixer == false)
        #expect(state.demandsBrightness == false)
        #expect(state.placedControlIDs.isEmpty)
        state.isGalleryPresented = true
        #expect(state.demandsSoundMixer && state.demandsBrightness)
    }

    @Test func menuBarSpacingDemandFollowsThePlacedModuleOnly() {
        var state = loadedState([.init(id: "brightness.3", size: .wide)])
        #expect(state.demandsMenuBarSpacing == false)
        state.layout?.entries = [.init(id: "menuBarSpacing", size: .wide)]
        #expect(state.demandsMenuBarSpacing)
        #expect(state.demandsBrightness == false)
        #expect(state.containsPlusModules)
        state.layout?.entries = []
        #expect(state.demandsMenuBarSpacing == false)
        // The gallery offers the module without data, and streaming makes the Mac look for apps.
        state.isGalleryPresented = true
        #expect(state.demandsMenuBarSpacing == false)
    }

    @Test func statusAndUsageDemandFollowsPlacedModulesOnly() {
        var state = loadedState([.init(id: "status.cpu", size: .small)])
        #expect(state.demandsSystemMonitor)
        #expect(state.demandsCodexUsage == false)
        #expect(state.demandsClaudeUsage == false)
        state.layout?.entries = [.init(id: "usage.codex", size: .wide), .init(id: "status.network", size: .wide)]
        #expect(state.demandsSystemMonitor)
        #expect(state.demandsCodexUsage)
        #expect(state.demandsClaudeUsage == false)
        state.layout?.entries = [.init(id: "usage.claude", size: .small)]
        #expect(state.demandsSystemMonitor == false)
        #expect(state.demandsClaudeUsage)
        // The gallery offers every metric and agent without live data.
        state.layout?.entries = []
        state.isGalleryPresented = true
        #expect(state.demandsSystemMonitor == false)
        #expect(state.demandsCodexUsage == false)
        #expect(state.demandsClaudeUsage == false)
    }

    @Test func placedControlIDsIgnoreUnknownAndDuplicateEntries() {
        let state = loadedState([
            .init(id: "control.builtIn.2", size: .small),
            .init(id: "control.builtIn.2", size: .wide),
            .init(id: "control.shortcut.Focus", size: .small),
            .init(id: "control.mystery.1", size: .small),
            .init(id: "mixer.system", size: .wide),
        ])
        #expect(state.placedControlIDs == [.darkMode, .init(kind: .shortcut, value: "Focus")])
    }

    @Test func gallerySectionsHideEverythingAlreadyPlaced() {
        var state = loadedState([.init(id: "mixer.system", size: .wide), .init(id: "widget.clock", size: .small)])
        state.catalog = RemoteCustomizeCatalog(items: [
            .init(kind: .control(.darkMode), title: "Dark Mode", icon: .systemSymbol("moon")),
            systemVolumeItem,
            builtInDisplayItem,
        ])
        #expect(state.gallerySections.map(\.category) == [.controls, .brightness])
        state.searchQuery = "retina"
        #expect(state.gallerySections.map(\.category) == [.brightness])
    }
}
