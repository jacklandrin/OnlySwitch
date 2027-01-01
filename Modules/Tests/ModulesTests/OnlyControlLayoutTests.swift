import Foundation
import Testing
@testable import OnlyControl

struct OnlyControlLayoutTests {
    private func control(_ id: String, weight: Int, unit: OnlyControlControlUnit = .builtIn) -> OnlyControlCatalogEntry {
        let prefix = switch unit {
        case .builtIn: "switch-"
        case .shortcut: "shortcuts-"
        case .evolution: "evolution-"
        }
        return .init(kind: .control(.init(unit: unit, id: id)), title: id, symbolName: nil, iconData: nil,
                     legacyOrderKey: prefix + id, defaultWeight: weight)
    }

    private func media(_ source: OnlyControlMediaSource, weight: Int) -> OnlyControlCatalogEntry {
        .init(kind: .mediaPlayer(source), title: source.rawValue, symbolName: nil, iconData: nil,
              legacyOrderKey: "switch-\(source.switchType.legacyIdentifier)", defaultWeight: weight)
    }

    private let status = OnlyControlCatalogEntry(kind: .systemStatus(.cpu), title: "CPU", symbolName: "cpu",
                                                 iconData: nil, legacyOrderKey: nil, defaultWeight: 0)

    // MARK: Migration

    @Test func migrationOrdersAutoIncludedModulesByLegacyWeightThenDefaultWeight() {
        let catalog = [control("1", weight: 0), control("2", weight: 1), media(.radio, weight: 2), status]
        let layout = OnlyControlLayout.migrated(
            orderWeights: ["switch-2": 0, "switch-\(OnlyControlMediaSource.radio.switchType.legacyIdentifier)": 1],
            catalog: catalog
        )
        #expect(layout.version == OnlyControlLayout.currentVersion)
        #expect(layout.entries.map(\.id) == ["control.switch.2", "media.radio", "control.switch.1"])
        #expect(layout.entries.map(\.size) == [.small, .wide, .small])
        #expect(layout.removedIDs.isEmpty)
    }

    @Test func migrationBreaksWeightTiesByCatalogOrder() {
        let catalog = [control("B", weight: 5, unit: .shortcut), control("A", weight: 5, unit: .evolution), control("1", weight: 5)]
        let layout = OnlyControlLayout.migrated(orderWeights: [:], catalog: catalog)
        #expect(layout.entries.map(\.id) == ["control.shortcut.B", "control.evolution.A", "control.switch.1"])
    }

    @Test func migrationUsesLegacyPrefixesForShortcutsAndEvolutions() {
        let catalog = [control("1", weight: 0), control("Morning", weight: 1, unit: .shortcut), control("E-1", weight: 2, unit: .evolution)]
        let layout = OnlyControlLayout.migrated(orderWeights: ["evolution-E-1": -1, "shortcuts-Morning": 0, "switch-1": 3], catalog: catalog)
        #expect(layout.entries.map(\.id) == ["control.evolution.E-1", "control.shortcut.Morning", "control.switch.1"])
    }

    @Test func migrationIgnoresLegacyKeysWithoutCatalogEntries() {
        let layout = OnlyControlLayout.migrated(orderWeights: ["shortcuts-Gone": 0], catalog: [control("1", weight: 3)])
        #expect(layout.entries.map(\.id) == ["control.switch.1"])
    }

    @Test func migrationOfAnEmptyCatalogIsEmpty() {
        let layout = OnlyControlLayout.migrated(orderWeights: ["switch-1": 0], catalog: [])
        #expect(layout == OnlyControlLayout())
    }

    // MARK: Resolution

    @Test func resolutionSkipsUnavailableEntriesButKeepsThemStored() {
        var layout = OnlyControlLayout(entries: [.init(id: "control.shortcut.Gone", size: .small), .init(id: "status.cpu", size: .wide)])
        let resolved = layout.resolved(catalog: [status])
        #expect(resolved.map(\.id) == ["status.cpu"])
        #expect(resolved.first?.size == .wide)
        #expect(resolved.first?.entry == status)
        layout.remove(id: "status.cpu")
        #expect(layout.entries.map(\.id) == ["control.shortcut.Gone"])
    }

    @Test func resolutionAppendsNewAutoIncludedModulesAtDefaultSizeUnlessRemoved() {
        let layout = OnlyControlLayout(entries: [.init(id: "control.switch.1", size: .small)], removedIDs: ["control.switch.3"])
        let resolved = layout.resolved(catalog: [control("1", weight: 0), control("2", weight: 1), control("3", weight: 2), media(.spotify, weight: 3), status])
        #expect(resolved.map(\.id) == ["control.switch.1", "control.switch.2", "media.spotify"])
        #expect(resolved.last?.size == .wide)
    }

    @Test func resolutionNeverAppendsOptInModules() {
        let resolved = OnlyControlLayout().resolved(catalog: [status])
        #expect(resolved.isEmpty)
    }

    @Test func resolutionClampsDisallowedAndSkipsUnparseableEntries() {
        let layout = OnlyControlLayout(entries: [.init(id: "mixer.system", size: .small), .init(id: "future.module", size: .small)])
        let mixer = OnlyControlCatalogEntry(kind: .soundMixer(.system), title: "Sound", symbolName: "speaker.wave.2", iconData: nil, legacyOrderKey: nil, defaultWeight: 0)
        let resolved = layout.resolved(catalog: [mixer])
        #expect(resolved.map(\.id) == ["mixer.system"])
        #expect(resolved.map(\.size) == [.wide])
        // Clamping is a render-time decision; the stored size is untouched.
        #expect(layout.entries.first?.size == .small)
    }

    @Test func resolutionShowsDuplicateStoredIDsOnce() {
        let layout = OnlyControlLayout(entries: [.init(id: "status.cpu", size: .large), .init(id: "status.cpu", size: .small)])
        let resolved = layout.resolved(catalog: [status])
        #expect(resolved.map(\.id) == ["status.cpu"])
        #expect(resolved.first?.size == .large)
    }

    // MARK: Editing

    @Test func removingAutoIncludedRecordsItAndAddingClearsIt() {
        var layout = OnlyControlLayout(entries: [.init(id: "control.switch.1", size: .small)])
        layout.remove(id: "control.switch.1")
        #expect(layout.removedIDs == ["control.switch.1"])
        #expect(layout.entries.isEmpty)
        layout.add(.control(.init(unit: .builtIn, id: "1")))
        #expect(layout.removedIDs.isEmpty)
        #expect(layout.entries == [.init(id: "control.switch.1", size: .small)])
    }

    @Test func removingAnAutoAppendedMediaModuleHidesIt() {
        var layout = OnlyControlLayout()
        layout.remove(id: "media.radio")
        #expect(layout.removedIDs == ["media.radio"])
        #expect(layout.resolved(catalog: [media(.radio, weight: 0)]).isEmpty)
    }

    @Test func removingOptInModuleDoesNotRecordIt() {
        var layout = OnlyControlLayout(entries: [.init(id: "status.cpu", size: .small)])
        layout.remove(id: "status.cpu")
        #expect(layout.removedIDs.isEmpty)
        #expect(layout.entries.isEmpty)
    }

    @Test func addingIsIdempotentAndUsesTheDefaultSize() {
        var layout = OnlyControlLayout()
        layout.add(.brightness)
        layout.add(.brightness)
        #expect(layout.entries == [.init(id: "brightness", size: .wide)])
    }

    @Test func menuBarSpacingIsOptInAndNeverLarge() {
        let entry = OnlyControlCatalogEntry(kind: .menuBarSpacing, title: "Menu Bar Spacing", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0)
        var layout = OnlyControlLayout()
        #expect(layout.resolved(catalog: [entry]).isEmpty)
        layout.add(.menuBarSpacing)
        #expect(layout.entries == [.init(id: "menuBarSpacing", size: .wide)])
        let large = OnlyControlLayout(entries: [.init(id: "menuBarSpacing", size: .large)])
        #expect(large.resolved(catalog: [entry]).map(\.size) == [.wide])
    }

    @Test func addingAppendsAtTheEnd() {
        var layout = OnlyControlLayout(entries: [.init(id: "status.cpu", size: .small)])
        layout.add(.soundMixer(.app(bundleID: "com.spotify.client")))
        #expect(layout.entries.map(\.id) == ["status.cpu", "mixer.app.com.spotify.client"])
    }

    @Test func moveReordersDisplayedModulesAndKeepsUnavailableEntriesAtTheEnd() {
        var layout = OnlyControlLayout(entries: [
            .init(id: "control.switch.1", size: .small),
            .init(id: "control.shortcut.Gone", size: .small),
            .init(id: "status.cpu", size: .large),
        ])
        // Displayed (resolved) order: switch.1, status.cpu, switch.2 (auto-appended).
        layout.move(displayedIDs: ["control.switch.1", "status.cpu", "control.switch.2"], fromOffsets: [2], toOffset: 0)
        #expect(layout.entries.map(\.id) == ["control.switch.2", "control.switch.1", "status.cpu", "control.shortcut.Gone"])
        #expect(layout.entries.map(\.size) == [.small, .small, .large, .small])
    }

    @Test func moveForwardUsesArrayMoveOffsetSemantics() {
        var layout = OnlyControlLayout(entries: [
            .init(id: "control.switch.1", size: .small),
            .init(id: "control.switch.2", size: .small),
            .init(id: "control.switch.3", size: .small),
        ])
        layout.move(displayedIDs: layout.entries.map(\.id), fromOffsets: [0], toOffset: 2)
        #expect(layout.entries.map(\.id) == ["control.switch.2", "control.switch.1", "control.switch.3"])
        layout.move(displayedIDs: layout.entries.map(\.id), fromOffsets: [0], toOffset: 3)
        #expect(layout.entries.map(\.id) == ["control.switch.1", "control.switch.3", "control.switch.2"])
    }

    @Test func movePreservesRemovedIDs() {
        var layout = OnlyControlLayout(entries: [.init(id: "control.switch.1", size: .small), .init(id: "status.cpu", size: .small)],
                                       removedIDs: ["control.switch.9"])
        layout.move(displayedIDs: ["control.switch.1", "status.cpu"], fromOffsets: [1], toOffset: 0)
        #expect(layout.removedIDs == ["control.switch.9"])
    }

    @Test func resizeRespectsAllowedSizesAndMaterializesAutoAppendedModules() {
        var layout = OnlyControlLayout()
        let catalog = [control("1", weight: 0)]
        layout.resize(id: "control.switch.1", to: .large, catalog: catalog)
        #expect(layout.entries == [.init(id: "control.switch.1", size: .large)])
        layout.resize(id: "control.switch.1", to: .banner, catalog: catalog)
        #expect(layout.entries == [.init(id: "control.switch.1", size: .large)])
    }

    @Test func resizingAnAutoAppendedModuleKeepsItsDisplayedPosition() {
        var layout = OnlyControlLayout(entries: [.init(id: "status.cpu", size: .small)])
        let catalog = [status, control("1", weight: 0), control("2", weight: 1)]
        layout.resize(id: "control.switch.1", to: .wide, catalog: catalog)
        #expect(layout.entries.map(\.id) == ["status.cpu", "control.switch.1", "control.switch.2"])
        #expect(layout.entries.map(\.size) == [.small, .wide, .small])
    }

    @Test func resizeIgnoresUnknownAndUndisplayedIDs() {
        var layout = OnlyControlLayout(entries: [.init(id: "status.cpu", size: .small)])
        layout.resize(id: "future.module", to: .wide, catalog: [status])
        layout.resize(id: "control.switch.7", to: .wide, catalog: [status])
        #expect(layout.entries == [.init(id: "status.cpu", size: .small)])
    }

    // MARK: Coding

    @Test func decodingToleratesUnknownSizeAndPreservesUnknownIDs() throws {
        let json = #"{"version":1,"entries":[{"id":"status.cpu","size":"huge"},{"id":"future.x","size":"small"}],"removedIDs":[]}"#
        let layout = try JSONDecoder().decode(OnlyControlLayout.self, from: Data(json.utf8))
        #expect(layout.entries == [.init(id: "status.cpu", size: .small), .init(id: "future.x", size: .small)])
    }

    @Test func encodingRoundTrips() throws {
        let layout = OnlyControlLayout(entries: [.init(id: "media.radio", size: .large)], removedIDs: ["control.switch.4"])
        let decoded = try JSONDecoder().decode(OnlyControlLayout.self, from: JSONEncoder().encode(layout))
        #expect(decoded == layout)
    }

    @Test func currentVersionIsOne() {
        #expect(OnlyControlLayout.currentVersion == 1)
        #expect(OnlyControlLayout().version == 1)
    }

    // MARK: Home Assistant

    private func entity(_ id: String, isOffered: Bool = true) -> OnlyControlCatalogEntry {
        .init(kind: .homeAssistant(entityID: id), title: id, symbolName: nil, iconData: nil, legacyOrderKey: nil,
              defaultWeight: 0, isOffered: isOffered)
    }

    /// Without a server its modules are not shown, but they return in their place and size.
    @Test func homeAssistantModulesSurviveACatalogWithoutThem() throws {
        var layout = OnlyControlLayout(entries: [
            .init(id: "ha.light.desk_lamp", size: .banner), .init(id: "status.cpu", size: .small),
            .init(id: "ha.switch.pump", size: .wide),
        ])
        let stored = layout
        #expect(layout.resolved(catalog: [status]).map(\.id) == ["status.cpu"])
        layout = try JSONDecoder().decode(OnlyControlLayout.self, from: JSONEncoder().encode(layout))
        #expect(layout == stored)

        let modules = layout.resolved(catalog: [entity("switch.pump"), status, entity("light.desk_lamp")])
        #expect(modules.map(\.id) == ["ha.light.desk_lamp", "status.cpu", "ha.switch.pump"])
        #expect(modules.map(\.size) == [.banner, .small, .wide])
    }

    @Test func editingWithoutAServerKeepsHomeAssistantModules() {
        var layout = OnlyControlLayout(entries: [
            .init(id: "ha.light.desk_lamp", size: .banner), .init(id: "status.cpu", size: .small),
        ])
        layout.add(.brightness)
        layout.move(displayedIDs: ["status.cpu", "brightness"], fromOffsets: [1], toOffset: 0)
        layout.remove(id: "status.cpu")
        #expect(layout.entries.map(\.id) == ["brightness", "ha.light.desk_lamp"])
        #expect(layout.entries.last?.size == .banner)
    }

    @Test func anOfferedEntityIsNotPlacedByItself() {
        let catalog = [entity("switch.pump"), status]
        #expect(OnlyControlLayout().resolved(catalog: catalog).isEmpty)
        #expect(OnlyControlLayout.migrated(orderWeights: [:], catalog: catalog).entries.isEmpty)
    }

    @Test func addingAndRemovingAnEntityLeavesNoTrace() {
        var layout = OnlyControlLayout()
        layout.add(.homeAssistant(entityID: "light.desk_lamp"))
        #expect(layout.entries == [.init(id: "ha.light.desk_lamp", size: .wide)])
        layout.remove(id: "ha.light.desk_lamp")
        #expect(layout == OnlyControlLayout())
    }
}
