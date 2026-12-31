import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeModuleKindTests {
    @Test(arguments: [
        (RemoteCustomizeModuleKind.control(.init(kind: .builtIn, value: "2")), "control.builtIn.2"),
        (.control(.init(kind: .shortcut, value: "Focus.Mode v2")), "control.shortcut.Focus.Mode v2"),
        (.control(.init(kind: .evolution, value: "0A1B")), "control.evolution.0A1B"),
        (.systemVolume, "mixer.system"),
        (.appVolume(appID: "com.apple.Music"), "mixer.app.com.apple.Music"),
        (.brightness(displayID: 0), "brightness.0"),
        (.brightness(displayID: 4_294_967_295), "brightness.4294967295"),
        (.menuBarSpacing, "menuBarSpacing"),
        (.systemStatus(.cpu), "status.cpu"),
        (.systemStatus(.gpu), "status.gpu"),
        (.systemStatus(.memory), "status.memory"),
        (.systemStatus(.disk), "status.disk"),
        (.systemStatus(.network), "status.network"),
        (.systemStatus(.battery), "status.battery"),
        (.agentUsage(.codex), "usage.codex"),
        (.agentUsage(.claude), "usage.claude"),
    ])
    func persistentIDRoundTrips(kind: RemoteCustomizeModuleKind, id: String) {
        #expect(kind.persistentID == id)
        #expect(RemoteCustomizeModuleKind(persistentID: id) == kind)
    }

    @Test(arguments: [
        "", "control.", "control.builtIn", "control.builtIn.", "control.unknown.2", "control..2",
        "mixer.app.", "mixer.systems", "mixer.", "brightness.", "brightness.-1", "brightness.abc",
        "brightness.4294967296", "widget.clock", "menuBarSpacing.", "menuBarSpacing.1", "menubarspacing",
        "status.", "status", "status.CPU", "status.cpuu", "status.fan", "usage.", "usage", "usage.Codex", "usage.gemini",
    ])
    func malformedIDsAreRejected(id: String) {
        #expect(RemoteCustomizeModuleKind(persistentID: id) == nil)
    }

    @Test func controlsAreFreeAndSlidersNeedTheirPlusFeature() {
        #expect(RemoteCustomizeModuleKind.control(.darkMode).plusFeature == nil)
        #expect(RemoteCustomizeModuleKind.systemVolume.plusFeature == .soundMixer)
        #expect(RemoteCustomizeModuleKind.appVolume(appID: "a").plusFeature == .soundMixer)
        #expect(RemoteCustomizeModuleKind.brightness(displayID: 1).plusFeature == .brightness)
        #expect(RemoteCustomizeModuleKind.menuBarSpacing.plusFeature == .menuBarSpacing)
        #expect(RemoteCustomizeModuleCategory.allCases == [.controls, .soundMixer, .brightness, .menuBarSpacing, .systemStatus, .agentUsage])
        #expect(RemoteCustomizeModuleCategory.allCases.map(\.plusFeature) == [nil, .soundMixer, .brightness, .menuBarSpacing, nil, nil])
    }

    @Test func categoriesFollowTheOwningTab() {
        #expect(RemoteCustomizeModuleKind.control(.init(kind: .shortcut, value: "Focus")).category == .controls)
        #expect(RemoteCustomizeModuleKind.systemVolume.category == .soundMixer)
        #expect(RemoteCustomizeModuleKind.appVolume(appID: "a").category == .soundMixer)
        #expect(RemoteCustomizeModuleKind.brightness(displayID: 1).category == .brightness)
        #expect(RemoteCustomizeModuleKind.menuBarSpacing.category == .menuBarSpacing)
    }

    @Test func sizesAreLimitedPerKind() {
        let control = RemoteCustomizeModuleKind.control(.darkMode)
        #expect(control.allowedSizes == [.small, .wide])
        #expect(control.defaultSize == .small)
        #expect(control.clampedSize(.banner) == .small)
        #expect(control.clampedSize(.wide) == .wide)
        for slider in [RemoteCustomizeModuleKind.systemVolume, .appVolume(appID: "a"), .brightness(displayID: 1), .menuBarSpacing] {
            #expect(slider.allowedSizes == [.wide, .banner])
            #expect(slider.defaultSize == .wide)
            #expect(slider.clampedSize(.small) == .wide)
            #expect(slider.clampedSize(.banner) == .banner)
        }
    }

    @Test func statusAndUsageModulesAreFreeAndHaveTheirOwnCategories() {
        for metric in SystemMonitorMetric.allCases {
            #expect(RemoteCustomizeModuleKind.systemStatus(metric).category == .systemStatus)
            #expect(RemoteCustomizeModuleKind.systemStatus(metric).plusFeature == nil)
            #expect(RemoteCustomizeModuleKind.systemStatus(metric).brandImageName == nil)
        }
        for agent in RemoteCustomizeAgent.allCases {
            #expect(RemoteCustomizeModuleKind.agentUsage(agent).category == .agentUsage)
            #expect(RemoteCustomizeModuleKind.agentUsage(agent).plusFeature == nil)
            #expect(RemoteCustomizeModuleKind.agentUsage(agent).brandImageName == agent.imageName)
        }
        #expect(RemoteCustomizeModuleKind.control(.darkMode).brandImageName == nil)
    }

    @Test func statusDefaultsSmallAndUsageDefaultsWide() {
        let status = RemoteCustomizeModuleKind.systemStatus(.cpu)
        #expect(status.allowedSizes == [.small, .wide])
        #expect(status.defaultSize == .small)
        #expect(status.clampedSize(.banner) == .small)
        #expect(status.clampedSize(.wide) == .wide)
        let usage = RemoteCustomizeModuleKind.agentUsage(.claude)
        #expect(usage.allowedSizes == [.wide, .small])
        #expect(usage.defaultSize == .wide)
        #expect(usage.clampedSize(.banner) == .wide)
        #expect(usage.clampedSize(.small) == .small)
    }

    @Test func mediaPlayersDefaultToWideButKeepSavedSmall() {
        for id in RemoteControlID.mediaPlayers {
            let kind = RemoteCustomizeModuleKind.control(id)
            #expect(kind.allowedSizes == [.wide, .small])
            #expect(kind.defaultSize == .wide)
            #expect(kind.clampedSize(.small) == .small)
            #expect(kind.clampedSize(.banner) == .wide)
        }
        #expect(RemoteCustomizeModuleKind.control(.init(kind: .builtIn, value: "2")).defaultSize == .small)
        #expect(RemoteCustomizeModuleKind.control(.init(kind: .shortcut, value: "8192")).defaultSize == .small)
    }

    @Test func addingAMediaPlayerPlacesItWide() {
        var layout = MacCustomizeLayout(macID: UUID(), entries: [.init(id: "control.builtIn.8192", size: .small)])
        layout.add(.control(.spotifyPlayer), title: "Spotify")
        #expect(layout.entries.map(\.size) == [.small, .wide])
        #expect(layout.modules.map(\.size) == [.small, .wide])
    }

    @Test func sizeSpansAndPersistedRawValues() {
        #expect(RemoteCustomizeModuleSize.small.span == .init(columns: 1, rows: 1))
        #expect(RemoteCustomizeModuleSize.wide.span == .init(columns: 2, rows: 1))
        #expect(RemoteCustomizeModuleSize.banner.span == .init(columns: RemoteCustomizeGridPacker.maximumColumns, rows: 1))
        // Persistence contract: never rename.
        #expect(RemoteCustomizeModuleSize.allCases.map(\.rawValue) == ["small", "wide", "banner"])
    }
}
