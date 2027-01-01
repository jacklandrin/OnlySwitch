import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct MacCustomizeLayoutTests {
    private let mac = UUID(uuidString: "00000000-0000-0000-0000-000000000301")!

    @Test func decodingKeepsUnknownModulesAndClampsDisplayedSizes() throws {
        let json = """
        {"macID":"00000000-0000-0000-0000-000000000301","version":1,"entries":[
          {"id":"control.builtIn.2","size":"huge"},
          {"id":"widget.clock","size":"small"},
          {"id":"mixer.system","size":"small","title":"System Volume"},
          {"id":"control.builtIn.2","size":"wide"}
        ]}
        """
        let layout = try JSONDecoder().decode(MacCustomizeLayout.self, from: Data(json.utf8))
        #expect(layout.entries.count == 4)
        #expect(layout.entries[0].size == .small)
        #expect(layout.modules.map(\.id) == ["control.builtIn.2", "mixer.system"])
        #expect(layout.modules.map(\.size) == [.small, .wide])
        #expect(layout.modules[0].kind == .control(.darkMode))
        #expect(layout.modules[1].title == "System Volume")
        #expect(layout.modules[1].kind == .systemVolume)
    }

    @Test func missingVersionDecodesAsVersionOneAndEncodingRoundTrips() throws {
        let json = #"{"macID":"00000000-0000-0000-0000-000000000301","entries":[]}"#
        let decoded = try JSONDecoder().decode(MacCustomizeLayout.self, from: Data(json.utf8))
        #expect(decoded == MacCustomizeLayout(macID: mac))
        #expect(decoded.version == 1)
        #expect(MacCustomizeLayout.currentVersion == 1)
        let layout = MacCustomizeLayout(macID: mac, entries: [.init(id: "brightness.1", size: .banner, title: "Studio Display")])
        #expect(try JSONDecoder().decode(MacCustomizeLayout.self, from: JSONEncoder().encode(layout)) == layout)
    }

    @Test func reEncodingPreservesUnknownEntriesAndANewerVersion() throws {
        let json = """
        {"macID":"00000000-0000-0000-0000-000000000301","version":7,"entries":[
          {"id":"widget.clock","size":"small","title":"Clock"},
          {"id":"mixer.system","size":"banner"}
        ]}
        """
        let decoded = try JSONDecoder().decode(MacCustomizeLayout.self, from: Data(json.utf8))
        #expect(decoded.version == 7)
        let reDecoded = try JSONDecoder().decode(MacCustomizeLayout.self, from: JSONEncoder().encode(decoded))
        #expect(reDecoded == decoded)
        #expect(reDecoded.entries.map(\.id) == ["widget.clock", "mixer.system"])
        #expect(reDecoded.entries[0].title == "Clock")
    }

    /// Older and newer app versions may have saved the layout: every entry survives, known or not.
    @Test func savedLayoutsKeepMenuBarSpacingAndUnknownKinds() throws {
        let json = """
        {"macID":"00000000-0000-0000-0000-000000000301","version":1,"entries":[
          {"id":"menuBarSpacing.left","size":"small","title":"Later"},
          {"id":"menuBarSpacing","size":"small","title":"Menu Bar Spacing"},
          {"id":"widget.clock","size":"banner"},
          {"id":"brightness.1","size":"wide"}
        ]}
        """
        var layout = try JSONDecoder().decode(MacCustomizeLayout.self, from: Data(json.utf8))
        #expect(layout.modules.map(\.kind) == [.menuBarSpacing, .brightness(displayID: 1)])
        #expect(layout.modules.map(\.size) == [.wide, .wide])   // a slider is never small
        #expect(layout.version == MacCustomizeLayout.currentVersion)

        layout.resize(id: "menuBarSpacing", to: .banner)
        layout.add(.menuBarSpacing, title: "Menu Bar Spacing")   // already placed
        let saved = try JSONDecoder().decode(MacCustomizeLayout.self, from: JSONEncoder().encode(layout))
        #expect(saved == layout)
        #expect(saved.entries == [
            .init(id: "menuBarSpacing.left", size: .small, title: "Later"),
            .init(id: "menuBarSpacing", size: .banner, title: "Menu Bar Spacing"),
            .init(id: "widget.clock", size: .banner),
            .init(id: "brightness.1", size: .wide),
        ])

        layout.remove(id: "menuBarSpacing")
        #expect(layout.entries.map(\.id) == ["menuBarSpacing.left", "widget.clock", "brightness.1"])
    }

    /// The id and the version are persistence contracts. The title is all that is known while the Mac is offline.
    @Test func homeAssistantModulesKeepTheirTitleAndNeedNoNewVersion() throws {
        #expect(MacCustomizeLayout.currentVersion == 1)
        var layout = MacCustomizeLayout(macID: UUID(), entries: [])
        layout.add(.homeAssistant(entityID: "light.desk_lamp"), title: "Desk Lamp")
        layout.add(.homeAssistant(entityID: "light.desk_lamp"), title: "Again")   // already placed
        let saved = try JSONDecoder().decode(MacCustomizeLayout.self, from: JSONEncoder().encode(layout))
        #expect(saved.version == 1)
        #expect(saved.entries == [.init(id: "ha.light.desk_lamp", size: .wide, title: "Desk Lamp")])
        #expect(saved.modules.map(\.kind) == [.homeAssistant(entityID: "light.desk_lamp")])
        #expect(saved.modules.map(\.title) == ["Desk Lamp"])
    }

    @Test func undecodableDataThrows() {
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(MacCustomizeLayout.self, from: Data(#"{"entries":[]}"#.utf8))
        }
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(MacCustomizeLayout.self, from: Data(#"{"macID":"00000000-0000-0000-0000-000000000301"}"#.utf8))
        }
    }

    @Test func modulesDoNotDependOnLiveDataSoMissingSourcesStayVisible() {
        let layout = MacCustomizeLayout(macID: mac, entries: [
            .init(id: "control.builtIn.512", size: .small, title: "AirPods"),
            .init(id: "mixer.app.com.spotify.client", size: .wide, title: "Spotify"),
            .init(id: "brightness.7", size: .wide, title: "Studio Display"),
        ])
        #expect(layout.modules.map(\.id) == ["control.builtIn.512", "mixer.app.com.spotify.client", "brightness.7"])
        #expect(layout.modules.map(\.title) == ["AirPods", "Spotify", "Studio Display"])
    }

    @Test func addingSkipsDuplicatesAndUsesTheDefaultSize() {
        var layout = MacCustomizeLayout(macID: mac)
        layout.add(.systemVolume, title: "System Volume")
        layout.add(.systemVolume, title: "System Volume")
        layout.add(.control(.darkMode), title: "Dark Mode")
        #expect(layout.entries == [
            .init(id: "mixer.system", size: .wide, title: "System Volume"),
            .init(id: "control.builtIn.2", size: .small, title: "Dark Mode"),
        ])
    }

    @Test func removingAndResizingOnlyTouchTheTarget() {
        var layout = MacCustomizeLayout(macID: mac, entries: [
            .init(id: "control.builtIn.2", size: .small),
            .init(id: "mixer.system", size: .wide),
            .init(id: "widget.clock", size: .small),
        ])
        layout.resize(id: "mixer.system", to: .banner)
        layout.resize(id: "mixer.system", to: .small)          // not allowed for sliders: ignored
        layout.resize(id: "control.builtIn.2", to: .wide)
        layout.resize(id: "widget.clock", to: .wide)           // unknown kind: ignored
        layout.resize(id: "brightness.9", to: .banner)         // not placed: ignored
        #expect(layout.entries.map(\.size) == [.wide, .banner, .small])
        layout.remove(id: "control.builtIn.2")
        layout.remove(id: "control.builtIn.8")                 // not placed: ignored
        #expect(layout.entries.map(\.id) == ["mixer.system", "widget.clock"])
    }

    @Test func movingKeepsUndisplayedEntriesAtTheEnd() {
        var layout = MacCustomizeLayout(macID: mac, entries: [
            .init(id: "control.builtIn.2", size: .small),
            .init(id: "future.thing", size: .small),
            .init(id: "mixer.system", size: .wide),
            .init(id: "brightness.1", size: .wide),
        ])
        layout.move(fromOffsets: [2], toOffset: 0)
        #expect(layout.entries.map(\.id) == ["brightness.1", "control.builtIn.2", "mixer.system", "future.thing"])
        layout.moveByOne(id: "brightness.1", forward: true)
        #expect(layout.entries.map(\.id) == ["control.builtIn.2", "brightness.1", "mixer.system", "future.thing"])
        layout.moveByOne(id: "control.builtIn.2", forward: false)   // already first
        layout.moveByOne(id: "mixer.system", forward: true)         // already last displayed
        layout.moveByOne(id: "future.thing", forward: false)        // not displayed
        #expect(layout.entries.map(\.id) == ["control.builtIn.2", "brightness.1", "mixer.system", "future.thing"])
        layout.moveByOne(id: "mixer.system", forward: false)
        #expect(layout.entries.map(\.id) == ["control.builtIn.2", "mixer.system", "brightness.1", "future.thing"])
    }

    @Test func movingToTheEndFollowsArrayMoveSemantics() {
        var layout = MacCustomizeLayout(macID: mac, entries: [
            .init(id: "control.builtIn.2", size: .small),
            .init(id: "control.builtIn.8", size: .small),
            .init(id: "mixer.system", size: .wide),
        ])
        layout.move(fromOffsets: [0], toOffset: 3)
        #expect(layout.entries.map(\.id) == ["control.builtIn.8", "mixer.system", "control.builtIn.2"])
    }

    @Test func seedingCopiesTheControlsTabSelectionInOrderWithTitles() {
        let dashboard = MacDashboardLayout(
            macID: mac,
            selectedControlIDs: [.darkMode, .mute, .airPods],
            order: [.mute, .emptyTrash, .darkMode]
        )
        let catalog = RemoteCatalogCache(revision: 1, controls: [
            Self.descriptor(.darkMode, "Dark Mode"), Self.descriptor(.mute, "Mute"),
        ])
        let layout = MacCustomizeLayout.seeded(macID: mac, dashboard: dashboard, catalog: catalog)
        #expect(layout.macID == mac)
        #expect(layout.version == MacCustomizeLayout.currentVersion)
        #expect(layout.entries == [
            .init(id: "control.builtIn.8", size: .small, title: "Mute"),
            .init(id: "control.builtIn.2", size: .small, title: "Dark Mode"),
            .init(id: "control.builtIn.512", size: .small, title: nil),
        ])
        #expect(MacCustomizeLayout.seeded(macID: mac, dashboard: nil, catalog: catalog)
            == RemoteDefaultControls.customize(macID: mac, catalog: catalog))
    }

    @Test func seedingDeduplicatesTheOrderAndSortsUnorderedSelectionsByPersistentID() {
        let dashboard = MacDashboardLayout(
            macID: mac,
            selectedControlIDs: [.darkMode, .mute, .airPods, .emptyTrash],
            order: [.darkMode, .darkMode]
        )
        let layout = MacCustomizeLayout.seeded(macID: mac, dashboard: dashboard, catalog: nil)
        #expect(layout.entries.map(\.id) == [
            "control.builtIn.2", "control.builtIn.16384", "control.builtIn.512", "control.builtIn.8",
        ])
        #expect(layout.entries.allSatisfy { $0.size == .small && $0.title == nil })
    }

    private static func descriptor(_ id: RemoteControlID, _ title: String) -> RemoteControlDescriptor {
        .init(id: id, title: title, behavior: .switch, icon: .systemSymbol("switch.2"), isAvailable: true,
              unavailableReason: nil, isDestructive: false, supportsStatus: true, supportsSecondaryInformation: false)
    }
}
