import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteDefaultControlsTests {
    private let mac = UUID(uuidString: "00000000-0000-0000-0000-000000000E01")!

    private func descriptor(_ id: RemoteControlID, title: String, available: Bool = true) -> RemoteControlDescriptor {
        .init(id: id, title: title, behavior: .switch, icon: .systemSymbol("switch.2"), isAvailable: available,
              unavailableReason: available ? nil : "Unavailable on this Mac", isDestructive: false,
              supportsStatus: false, supportsSecondaryInformation: false)
    }

    @Test func defaultsPinProductionIdsAndRequestedOrder() {
        #expect(RemoteDefaultControls.orderedIDs.map(\.kind) == [.builtIn, .builtIn, .builtIn, .builtIn])
        #expect(RemoteDefaultControls.orderedIDs.map(\.value) == ["2", "8192", "1", "16"])
        let dashboard = RemoteDefaultControls.dashboard(macID: mac)
        #expect(dashboard.macID == mac)
        #expect(dashboard.order == RemoteDefaultControls.orderedIDs)
        #expect(dashboard.selectedControlIDs == Set(RemoteDefaultControls.orderedIDs))
    }

    @Test func freshCustomizeHasSixDefaultsEvenWithoutCatalogData() {
        let expected = ["control.builtIn.2", "control.builtIn.8192", "control.builtIn.1", "control.builtIn.16", "status.cpu", "status.memory"]
        for cache in [nil, RemoteCatalogCache(revision: 1, controls: [])] {
            let layout = RemoteDefaultControls.customize(macID: mac, catalog: cache)
            #expect(layout.macID == mac)
            #expect(layout.entries.map(\.id) == expected)
            #expect(layout.entries.map(\.size) == [.small, .wide, .small, .small, .small, .small])
            #expect(layout.entries.allSatisfy { $0.title?.isEmpty == false })
            #expect(MacCustomizeLayout.seeded(macID: mac, dashboard: nil, catalog: cache) == layout)
        }
    }

    @Test func unavailableCatalogControlsKeepTheirDefaultSlotAndHostTitle() {
        let cache = RemoteCatalogCache(revision: 1, controls: [descriptor(.darkMode, title: "Host Dark", available: false)])
        let layout = RemoteDefaultControls.customize(macID: mac, catalog: cache)
        #expect(layout.entries.count == 6)
        #expect(layout.entries.first?.id == "control.builtIn.2")
        #expect(layout.entries.first?.title == "Host Dark")
    }

    @Test func savedDashboardOrderAndIntentionalEmptySelectionRemainAuthoritative() {
        let custom = MacDashboardLayout(macID: mac, selectedControlIDs: [.darkMode, .init(kind: .shortcut, value: "mine")],
                                        order: [.init(kind: .shortcut, value: "mine"), .darkMode])
        #expect(MacCustomizeLayout.seeded(macID: mac, dashboard: custom, catalog: nil).entries.map(\.id) == [
            "control.shortcut.mine", "control.builtIn.2",
        ])
        let empty = MacDashboardLayout(macID: mac, selectedControlIDs: [], order: [])
        #expect(MacCustomizeLayout.seeded(macID: mac, dashboard: empty, catalog: nil).entries.isEmpty)
    }

    @Test func defaultPlaceholdersAreDisabledAndCannotAuthorizeMissingCommands() throws {
        let paired = PairedMac(id: mac, displayName: "Mac", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        let realDark = descriptor(.darkMode, title: "Host Dark")
        var state = DashboardFeature.State(pairedMacs: [paired], selectedMacID: mac, descriptors: [realDark],
                                           orderedSelectedIDs: RemoteDefaultControls.orderedIDs + [.init(kind: .shortcut, value: "missing")],
                                           connectionState: .authenticated)
        state.activeSessionID = UUID()
        #expect(state.displayDescriptors.map(\.id) == RemoteDefaultControls.orderedIDs)
        #expect(state.displayDescriptors.first == realDark)
        #expect(state.displayDescriptor(for: .darkMode) == realDark)
        #expect(state.visibleDescriptors == [realDark])
        #expect(state.subscriptionControlIDs == [.darkMode])
        #expect(state.canTrigger(.darkMode))
        for id in RemoteDefaultControls.orderedIDs.dropFirst() {
            let placeholder = try #require(RemoteDefaultControls.placeholder(for: id))
            #expect(placeholder.id == id)
            #expect(placeholder.isAvailable == false)
            #expect(placeholder.localizedTitle.isEmpty == false)
            #expect(state.displayDescriptor(for: id) == placeholder)
            #expect(state.canTrigger(id) == false)
        }
        #expect(RemoteDefaultControls.placeholder(for: .init(kind: .builtIn, value: "32")) == nil)
        #expect(RemoteDefaultControls.placeholder(for: .init(kind: .shortcut, value: "missing")) == nil)
        #expect(state.displayDescriptor(for: .init(kind: .shortcut, value: "missing")) == nil)
        let realRadio = descriptor(.init(kind: .builtIn, value: "8192"), title: "Host Radio")
        state.descriptors.append(realRadio)
        #expect(state.displayDescriptors[1] == realRadio)
        #expect(state.visibleDescriptors == [realDark, realRadio])
        #expect(state.subscriptionControlIDs == [.darkMode, realRadio.id])
        #expect(state.canTrigger(realRadio.id))
    }
}
