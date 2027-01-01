import Foundation
import Testing
import Switches
@testable import OnlyControl

struct OnlyControlModuleKindTests {
    static let samples: [OnlyControlModuleKind] = [
        .control(.init(unit: .builtIn, id: "1")),
        .control(.init(unit: .shortcut, id: "Morning.Routine v2")),
        .control(.init(unit: .evolution, id: "5A1F8C2E-0B7D-4C55-9B7A-2D1C3E4F5A6B")),
        .mediaPlayer(.radio), .mediaPlayer(.appleMusic), .mediaPlayer(.spotify), .mediaPlayer(.backgroundNoise),
        .soundMixer(.system), .soundMixer(.app(bundleID: "com.google.Chrome")),
        .brightness, .menuBarSpacing,
        .agentUsage(.claude), .agentUsage(.codex),
        .systemStatus(.cpu), .systemStatus(.gpu), .systemStatus(.memory), .systemStatus(.disk), .systemStatus(.network),
        .systemStatus(.battery),
        .homeAssistant(entityID: "light.desk_lamp"), .homeAssistant(entityID: "sensor.a.b"),
    ]

    @Test(arguments: OnlyControlModuleKindTests.samples)
    func persistentIDRoundTrips(kind: OnlyControlModuleKind) {
        #expect(OnlyControlModuleKind(persistentID: kind.persistentID) == kind)
    }

    @Test func persistentIDsAreStableContract() {
        // These strings are persisted in user defaults and backups; never change them.
        #expect(OnlyControlModuleKind.control(.init(unit: .builtIn, id: "16")).persistentID == "control.switch.16")
        #expect(OnlyControlModuleKind.control(.init(unit: .shortcut, id: "A.B")).persistentID == "control.shortcut.A.B")
        #expect(OnlyControlModuleKind.control(.init(unit: .evolution, id: "E-1")).persistentID == "control.evolution.E-1")
        #expect(OnlyControlModuleKind.mediaPlayer(.backgroundNoise).persistentID == "media.backgroundNoise")
        #expect(OnlyControlModuleKind.mediaPlayer(.appleMusic).persistentID == "media.appleMusic")
        #expect(OnlyControlModuleKind.soundMixer(.system).persistentID == "mixer.system")
        #expect(OnlyControlModuleKind.soundMixer(.app(bundleID: "com.spotify.client")).persistentID == "mixer.app.com.spotify.client")
        #expect(OnlyControlModuleKind.brightness.persistentID == "brightness")
        #expect(OnlyControlModuleKind.menuBarSpacing.persistentID == "menuBarSpacing")
        #expect(OnlyControlModuleKind.agentUsage(.codex).persistentID == "usage.codex")
        #expect(OnlyControlModuleKind.systemStatus(.network).persistentID == "status.network")
    }

    @Test(arguments: [
        "", "control.switch.", "control.shortcut.", "control.evolution.", "control.widget.1", "mixer.app.",
        "media.", "media.vinyl", "status.fan", "usage.gemini", "brightness.display.1", "menuBarSpacing.1", "mixer.systemX", "unknown.thing",
        "ha", "ha.", "ha.light", "ha.light.", "ha..desk_lamp", "HA.light.desk_lamp",
    ])
    func malformedIDsDoNotParse(id: String) {
        #expect(OnlyControlModuleKind(persistentID: id) == nil)
    }

    @Test func shortcutNamesKeepEveryCharacterAfterThePrefix() {
        // Shortcut names may contain dots and spaces; only the prefix is structural.
        #expect(OnlyControlModuleKind(persistentID: "control.shortcut.control.switch.1")
            == .control(.init(unit: .shortcut, id: "control.switch.1")))
    }

    @Test func statusMetricRawValuesMatchSystemMonitorMetric() {
        #expect(OnlyControlStatusMetric.allCases.map(\.rawValue) == ["cpu", "gpu", "memory", "disk", "network", "battery"])
    }

    @Test func playerSwitchesMapToMediaSources() {
        #expect(OnlyControlMediaSource(switchType: .radioStation) == .radio)
        #expect(OnlyControlMediaSource(switchType: .applemusic) == .appleMusic)
        #expect(OnlyControlMediaSource(switchType: .spotify) == .spotify)
        #expect(OnlyControlMediaSource(switchType: .backNoises) == .backgroundNoise)
        #expect(OnlyControlMediaSource(switchType: .darkMode) == nil)
        #expect(OnlyControlMediaSource.radio.switchType == .radioStation)
    }

    @Test(arguments: OnlyControlMediaSource.allCases)
    func mediaSourceSwitchTypeRoundTrips(source: OnlyControlMediaSource) {
        #expect(OnlyControlMediaSource(switchType: source.switchType) == source)
    }

    @Test func onlyMusicAppsRequireAutomation() {
        #expect(OnlyControlMediaSource.allCases.filter(\.requiresAutomation) == [.appleMusic, .spotify])
    }

    @Test func allowedAndDefaultSizes() {
        #expect(OnlyControlModuleKind.control(.init(unit: .builtIn, id: "1")).allowedSizes == [.small, .wide, .large])
        #expect(OnlyControlModuleKind.mediaPlayer(.radio).allowedSizes == [.small, .wide, .large, .banner])
        #expect(OnlyControlModuleKind.soundMixer(.system).allowedSizes == [.wide, .banner])
        #expect(OnlyControlModuleKind.brightness.allowedSizes == [.wide, .large, .banner])
        #expect(OnlyControlModuleKind.menuBarSpacing.allowedSizes == [.wide, .banner])
        #expect(OnlyControlModuleKind.menuBarSpacing.defaultSize == .wide)
        #expect(OnlyControlModuleKind.agentUsage(.claude).allowedSizes == [.small, .wide, .large])
        #expect(OnlyControlModuleKind.systemStatus(.cpu).allowedSizes == [.small, .wide, .large])
        #expect(OnlyControlModuleKind.mediaPlayer(.spotify).defaultSize == .wide)
        #expect(OnlyControlModuleKind.soundMixer(.app(bundleID: "a")).defaultSize == .wide)
        #expect(OnlyControlModuleKind.brightness.defaultSize == .wide)
        #expect(OnlyControlModuleKind.agentUsage(.codex).defaultSize == .wide)
        #expect(OnlyControlModuleKind.systemStatus(.disk).defaultSize == .small)
        #expect(OnlyControlModuleKind.control(.init(unit: .shortcut, id: "S")).defaultSize == .small)
    }

    @Test(arguments: OnlyControlModuleKindTests.samples)
    func defaultSizeIsAlwaysAllowed(kind: OnlyControlModuleKind) {
        #expect(kind.allowedSizes.contains(kind.defaultSize))
    }

    @Test func clampedSizeFallsBackToDefault() {
        #expect(OnlyControlModuleKind.soundMixer(.system).clampedSize(.small) == .wide)
        #expect(OnlyControlModuleKind.soundMixer(.system).clampedSize(.large) == .wide)
        #expect(OnlyControlModuleKind.soundMixer(.system).clampedSize(.banner) == .banner)
        #expect(OnlyControlModuleKind.control(.init(unit: .builtIn, id: "1")).clampedSize(.banner) == .small)
        #expect(OnlyControlModuleKind.brightness.clampedSize(.small) == .wide)
        #expect(OnlyControlModuleKind.menuBarSpacing.clampedSize(.large) == .wide)
    }

    @Test func onlyControlsAndPlayersAreAutoIncluded() {
        let auto = Self.samples.filter(\.isAutoIncluded)
        #expect(auto.allSatisfy { kind in
            switch kind {
            case .control, .mediaPlayer: true
            default: false
            }
        })
        #expect(auto.count == 7)
    }

    @Test func categories() {
        #expect(OnlyControlModuleKind.control(.init(unit: .evolution, id: "E")).category == .controls)
        #expect(OnlyControlModuleKind.mediaPlayer(.radio).category == .media)
        #expect(OnlyControlModuleKind.soundMixer(.system).category == .sound)
        #expect(OnlyControlModuleKind.brightness.category == .display)
        #expect(OnlyControlModuleKind.agentUsage(.claude).category == .agentUsage)
        #expect(OnlyControlModuleKind.systemStatus(.gpu).category == .systemStatus)
        #expect(OnlyControlModuleKind.menuBarSpacing.category == .menuBarSpacing)
        #expect(OnlyControlModuleCategory.menuBarSpacing.titleKey == "Menu Bar Spacing")
        #expect(OnlyControlModuleCategory.allCases.filter { $0 != .menuBarSpacing && $0 != .homeAssistant }
            == [.controls, .media, .sound, .display, .agentUsage, .systemStatus])
    }

    @Test func spans() {
        #expect(OnlyControlModuleSize.small.span == .init(columns: 1, rows: 1))
        #expect(OnlyControlModuleSize.wide.span == .init(columns: 2, rows: 1))
        #expect(OnlyControlModuleSize.large.span == .init(columns: 2, rows: 2))
        #expect(OnlyControlModuleSize.banner.span == .init(columns: 4, rows: 1))
    }

    @Test func sizeRawValuesAreAPersistenceContract() {
        #expect(OnlyControlModuleSize.allCases.map(\.rawValue) == ["small", "wide", "large", "banner"])
    }

    // MARK: Home Assistant

    @Test func homeAssistantIDsAreStableContract() {
        #expect(OnlyControlModuleKind.homeAssistant(entityID: "light.desk_lamp").persistentID == "ha.light.desk_lamp")
        #expect(OnlyControlModuleKind(persistentID: "ha.light.desk_lamp") == .homeAssistant(entityID: "light.desk_lamp"))
    }

    /// Whether a light can be dimmed is not in its id, so every light has the sizes with a slider.
    @Test func lightsHaveTheSizesOfASlider() {
        let light = OnlyControlModuleKind.homeAssistant(entityID: "light.desk_lamp")
        #expect(light.allowedSizes == [.small, .wide, .banner])
        #expect(light.defaultSize == .wide)
        #expect(light.clampedSize(.large) == .wide)
        #expect(light.clampedSize(.banner) == .banner)
    }

    /// Only the domain counts, not a name that begins with it.
    @Test(arguments: ["switch.light", "fan.attic", "scene.movie", "button.bell", "sensor.light.level", "lights.desk"])
    func otherEntitiesAreSmallOrWide(entityID: String) {
        let kind = OnlyControlModuleKind.homeAssistant(entityID: entityID)
        #expect(kind.allowedSizes == [.small, .wide])
        #expect(kind.defaultSize == .small)
        #expect(kind.clampedSize(.banner) == .small)
    }

    @Test func homeAssistantIsTheLastCategoryAndNeverAddedByItself() {
        let kind = OnlyControlModuleKind.homeAssistant(entityID: "switch.pump")
        #expect(kind.category == .homeAssistant)
        #expect(kind.isAutoIncluded == false)
        #expect(OnlyControlModuleCategory.homeAssistant.titleKey == "Home Assistant")
        #expect(OnlyControlModuleCategory.allCases.last == .homeAssistant)
    }
}
