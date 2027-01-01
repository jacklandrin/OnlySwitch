import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeCatalogTests {
    /// Always offered, after the live items, in this order.
    private static let statusAndUsageIDs = [
        "status.cpu", "status.gpu", "status.memory", "status.disk", "status.network", "usage.codex", "usage.claude",
    ]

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
            "brightness.1", "brightness.5", "menuBarSpacing",
        ] + Self.statusAndUsageIDs)
        #expect(catalog.items.map(\.title) == [
            "Dark Mode", "Focus", "System Volume", "Music", "Built-in Retina Display", "Studio Display",
            "Menu Bar Spacing", "CPU", "GPU", "Memory", "Disk", "Network", "Codex", "Claude",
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
            .systemSymbol("arrow.left.and.right.square"),
            .systemSymbol("cpu"),
            .systemSymbol("rectangle.3.group"),
            .systemSymbol("memorychip"),
            .systemSymbol("internaldrive"),
            .systemSymbol("network"),
            .systemSymbol("gauge.with.needle"),
            .systemSymbol("gauge.with.needle"),
        ])
    }

    @Test func withoutSnapshotsOnlySystemVolumeAndSpacingAreOfferedForSliders() {
        let off = RemoteSoundMixerSnapshot(revision: 1, isEnabled: false, systemVolume: 0, output: nil, apps: mixer.apps)
        let statusAndUsage = SystemMonitorMetric.allCases.filter { $0 != .battery }.map(RemoteCustomizeModuleKind.systemStatus)
            + RemoteCustomizeAgent.allCases.map(RemoteCustomizeModuleKind.agentUsage)
        #expect(RemoteCustomizeCatalog(descriptors: [], soundMixer: off, brightness: nil).items.map(\.kind) == [.systemVolume, .menuBarSpacing] + statusAndUsage)
        #expect(RemoteCustomizeCatalog(descriptors: [], soundMixer: nil, brightness: nil).items.map(\.kind) == [.systemVolume, .menuBarSpacing] + statusAndUsage)
        #expect(RemoteCustomizeCatalog.empty.items.isEmpty)
    }

    @Test func sectionsHidePlacedItemsFilterBySearchAndKeepCategoryOrder() {
        let catalog = RemoteCustomizeCatalog(descriptors: [Self.descriptor(.darkMode, "Dark Mode")], soundMixer: mixer, brightness: displays)
        let all = catalog.sections(excluding: ["mixer.system"], query: "")
        #expect(all.map(\.category) == [.controls, .soundMixer, .brightness, .menuBarSpacing, .systemStatus, .agentUsage])
        #expect(all.map(\.id) == [.controls, .soundMixer, .brightness, .menuBarSpacing, .systemStatus, .agentUsage])
        #expect(all[3].items.map(\.id) == ["menuBarSpacing"])
        #expect(all[4].items.map(\.id) == Array(Self.statusAndUsageIDs.prefix(5)))
        #expect(all[5].items.map(\.id) == ["usage.codex", "usage.claude"])
        #expect(all[1].items.map(\.id) == ["mixer.app.com.apple.Music"])
        let searched = catalog.sections(excluding: [], query: "  music ")
        #expect(searched.map(\.category) == [.soundMixer])
        #expect(searched.first?.items.map(\.id) == ["mixer.app.com.apple.Music"])
        #expect(catalog.sections(excluding: [], query: "nothing matches").isEmpty)
    }

    @Test func aCategoryDisappearsOnceEverythingInItIsPlaced() {
        let catalog = RemoteCustomizeCatalog(descriptors: [Self.descriptor(.darkMode, "Dark Mode")], soundMixer: nil, brightness: nil)
        let sections = catalog.sections(excluding: ["control.builtIn.2", "menuBarSpacing", "widget.clock"], query: "")
        #expect(sections.map(\.category) == [.soundMixer, .systemStatus, .agentUsage])
        let allStatusPlaced = catalog.sections(excluding: Set(Self.statusAndUsageIDs.prefix(5)), query: "")
        #expect(allStatusPlaced.map(\.category) == [.controls, .soundMixer, .menuBarSpacing, .agentUsage])
    }

    @Test func searchFindsStatusAndUsageItems() {
        let catalog = RemoteCustomizeCatalog(descriptors: [], soundMixer: nil, brightness: nil)
        #expect(catalog.sections(excluding: [], query: "cpu").map(\.category) == [.systemStatus])
        #expect(catalog.sections(excluding: [], query: "claude").first?.items.map(\.id) == ["usage.claude"])
    }

    /// Only the ones ticked on the Mac. The symbol is that of the domain, so a switched lamp changes nothing here.
    @Test func homeAssistantDevicesComeLast() {
        let catalog = RemoteCustomizeCatalog(
            descriptors: [], soundMixer: nil, brightness: nil,
            homeAssistant: [
                .fixture("switch.coffee", name: "Coffee", control: .toggle, symbol: "power"),
                .fixture("switch.hidden", control: .toggle, isSelected: false),
                .fixture("light.desk_lamp", name: "Desk Lamp", state: "on", brightness: 40, symbol: "lightbulb.fill"),
            ]
        )
        #expect(catalog.items.map(\.id).suffix(3) == ["usage.claude", "ha.switch.coffee", "ha.light.desk_lamp"])
        #expect(catalog.items.map(\.title).suffix(2) == ["Coffee", "Desk Lamp"])
        #expect(catalog.items.map(\.icon).suffix(2) == [.systemSymbol("power"), .systemSymbol("lightbulb")])
        #expect(catalog.sections(excluding: ["ha.switch.coffee"], query: "").last?.items.map(\.id) == ["ha.light.desk_lamp"])
        #expect(catalog.sections(excluding: [], query: "desk").map(\.category) == [.homeAssistant])
    }

    @Test func theCatalogKeepsWhyThereAreNoDevices() {
        let key = "Home Assistant is not set up"
        let catalog = RemoteCustomizeCatalog(descriptors: [], soundMixer: nil, brightness: nil, homeAssistantNoticeKey: key)
        #expect(catalog.homeAssistantNoticeKey == key)
        #expect(catalog.items.contains { $0.kind.category == .homeAssistant } == false)
    }

    private static func descriptor(_ id: RemoteControlID, _ title: String) -> RemoteControlDescriptor {
        .init(id: id, title: title, behavior: .switch, icon: .systemSymbol("switch.2"), isAvailable: true,
              unavailableReason: nil, isDestructive: false, supportsStatus: true, supportsSecondaryInformation: false)
    }

    @Test func batteryIsOfferedOnlyWhenTheMacHasOne() {
        let with = RemoteCustomizeCatalog(descriptors: [], soundMixer: nil, brightness: nil, offersBattery: true)
        #expect(with.items.map(\.id).contains("status.battery"))
        let without = RemoteCustomizeCatalog(descriptors: [], soundMixer: nil, brightness: nil, offersBattery: false)
        #expect(without.items.map(\.id).contains("status.battery") == false)
    }
}
