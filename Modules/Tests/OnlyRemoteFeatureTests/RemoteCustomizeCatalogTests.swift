import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeCatalogTests {
    private let mixer = RemoteSoundMixerSnapshot(revision: 1, isEnabled: true, systemVolume: 40, output: nil, apps: [
        .init(id: "com.apple.Music", name: "Music", volume: 60, isMuted: false),
    ])
    private let displays = RemoteBrightnessSnapshot(revision: 1, displays: [
        .init(id: 1, name: "Built-in Retina Display", control: .native, level: 0.7, hasError: false),
        .init(id: 5, name: "Studio Display", control: .ddc, level: 0.4, hasError: false),
        .init(id: 9, name: "TV", control: .unavailable, level: 1, hasError: false),
    ])

    @Test func offersControlsSystemVolumeRunningAppsAndControllableDisplays() {
        let catalog = RemoteCustomizeCatalog(
            descriptors: [Self.descriptor(.darkMode, "Dark Mode"), Self.descriptor(.init(kind: .shortcut, value: "Focus"), "Focus")],
            soundMixer: mixer,
            brightness: displays
        )
        #expect(catalog.items.map(\.id) == [
            "control.builtIn.2", "control.shortcut.Focus", "mixer.system", "mixer.app.com.apple.Music",
            "brightness.1", "brightness.5",
        ])
        #expect(catalog.items.map(\.title) == [
            "Dark Mode", "Focus", "System Volume", "Music", "Built-in Retina Display", "Studio Display",
        ])
        #expect(catalog.items[1].isShortcut)
        #expect(catalog.items[0].isShortcut == false)
        #expect(catalog.items[2].isShortcut == false)
    }

    @Test func iconsFollowTheSourceTab() {
        let catalog = RemoteCustomizeCatalog(
            descriptors: [Self.descriptor(.darkMode, "Dark Mode")],
            soundMixer: mixer,
            brightness: displays
        )
        #expect(catalog.items.map(\.icon) == [
            .systemSymbol("switch.2"),
            .systemSymbol("speaker.wave.2.fill"),
            .systemSymbol("app.badge"),
            .systemSymbol("laptopcomputer"),
            .systemSymbol("display"),
        ])
    }

    @Test func withoutSnapshotsOnlySystemVolumeIsOfferedForSliders() {
        let off = RemoteSoundMixerSnapshot(revision: 1, isEnabled: false, systemVolume: 0, output: nil, apps: mixer.apps)
        #expect(RemoteCustomizeCatalog(descriptors: [], soundMixer: off, brightness: nil).items.map(\.kind) == [.systemVolume])
        #expect(RemoteCustomizeCatalog(descriptors: [], soundMixer: nil, brightness: nil).items.map(\.kind) == [.systemVolume])
        #expect(RemoteCustomizeCatalog.empty.items.isEmpty)
    }

    @Test func sectionsHidePlacedItemsFilterBySearchAndKeepCategoryOrder() {
        let catalog = RemoteCustomizeCatalog(descriptors: [Self.descriptor(.darkMode, "Dark Mode")], soundMixer: mixer, brightness: displays)
        let all = catalog.sections(excluding: ["mixer.system"], query: "")
        #expect(all.map(\.category) == [.controls, .soundMixer, .brightness])
        #expect(all.map(\.id) == [.controls, .soundMixer, .brightness])
        #expect(all[1].items.map(\.id) == ["mixer.app.com.apple.Music"])
        let searched = catalog.sections(excluding: [], query: "  music ")
        #expect(searched.map(\.category) == [.soundMixer])
        #expect(searched.first?.items.map(\.id) == ["mixer.app.com.apple.Music"])
        #expect(catalog.sections(excluding: [], query: "nothing matches").isEmpty)
    }

    @Test func aCategoryDisappearsOnceEverythingInItIsPlaced() {
        let catalog = RemoteCustomizeCatalog(descriptors: [Self.descriptor(.darkMode, "Dark Mode")], soundMixer: nil, brightness: nil)
        let sections = catalog.sections(excluding: ["control.builtIn.2", "widget.clock"], query: "")
        #expect(sections.map(\.category) == [.soundMixer])
    }

    private static func descriptor(_ id: RemoteControlID, _ title: String) -> RemoteControlDescriptor {
        .init(id: id, title: title, behavior: .switch, icon: .systemSymbol("switch.2"), isAvailable: true,
              unavailableReason: nil, isDestructive: false, supportsStatus: true, supportsSecondaryInformation: false)
    }
}
