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
    ])
    func persistentIDRoundTrips(kind: RemoteCustomizeModuleKind, id: String) {
        #expect(kind.persistentID == id)
        #expect(RemoteCustomizeModuleKind(persistentID: id) == kind)
    }

    @Test(arguments: [
        "", "control.", "control.builtIn", "control.builtIn.", "control.unknown.2", "control..2",
        "mixer.app.", "mixer.systems", "mixer.", "brightness.", "brightness.-1", "brightness.abc",
        "brightness.4294967296", "widget.clock",
    ])
    func malformedIDsAreRejected(id: String) {
        #expect(RemoteCustomizeModuleKind(persistentID: id) == nil)
    }

    @Test func controlsAreFreeAndSlidersNeedTheirPlusFeature() {
        #expect(RemoteCustomizeModuleKind.control(.darkMode).plusFeature == nil)
        #expect(RemoteCustomizeModuleKind.systemVolume.plusFeature == .soundMixer)
        #expect(RemoteCustomizeModuleKind.appVolume(appID: "a").plusFeature == .soundMixer)
        #expect(RemoteCustomizeModuleKind.brightness(displayID: 1).plusFeature == .brightness)
        #expect(RemoteCustomizeModuleCategory.allCases == [.controls, .soundMixer, .brightness])
        #expect(RemoteCustomizeModuleCategory.allCases.map(\.plusFeature) == [nil, .soundMixer, .brightness])
    }

    @Test func categoriesFollowTheOwningTab() {
        #expect(RemoteCustomizeModuleKind.control(.init(kind: .shortcut, value: "Focus")).category == .controls)
        #expect(RemoteCustomizeModuleKind.systemVolume.category == .soundMixer)
        #expect(RemoteCustomizeModuleKind.appVolume(appID: "a").category == .soundMixer)
        #expect(RemoteCustomizeModuleKind.brightness(displayID: 1).category == .brightness)
    }

    @Test func sizesAreLimitedPerKind() {
        let control = RemoteCustomizeModuleKind.control(.darkMode)
        #expect(control.allowedSizes == [.small, .wide])
        #expect(control.defaultSize == .small)
        #expect(control.clampedSize(.banner) == .small)
        #expect(control.clampedSize(.wide) == .wide)
        for slider in [RemoteCustomizeModuleKind.systemVolume, .appVolume(appID: "a"), .brightness(displayID: 1)] {
            #expect(slider.allowedSizes == [.wide, .banner])
            #expect(slider.defaultSize == .wide)
            #expect(slider.clampedSize(.small) == .wide)
            #expect(slider.clampedSize(.banner) == .banner)
        }
    }

    @Test func sizeSpansAndPersistedRawValues() {
        #expect(RemoteCustomizeModuleSize.small.span == .init(columns: 1, rows: 1))
        #expect(RemoteCustomizeModuleSize.wide.span == .init(columns: 2, rows: 1))
        #expect(RemoteCustomizeModuleSize.banner.span == .init(columns: RemoteCustomizeGridPacker.maximumColumns, rows: 1))
        // Persistence contract: never rename.
        #expect(RemoteCustomizeModuleSize.allCases.map(\.rawValue) == ["small", "wide", "banner"])
    }
}
