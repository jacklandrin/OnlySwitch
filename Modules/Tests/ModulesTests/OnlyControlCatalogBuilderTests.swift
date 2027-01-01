import Foundation
import Testing
import Switches
@testable import OnlyControl

struct OnlyControlCatalogBuilderTests {
    private func tile(_ type: SwitchType, weight: Int) -> ControlItemViewState {
        let isPlayer = OnlyControlMediaSource(switchType: type) != nil
        return .init(id: String(type.legacyIdentifier), title: "\(type)", iconData: Data([1]),
                     controlType: isPlayer ? .Player : .Switch, weight: weight)
    }

    @Test func playerSwitchesBecomeMediaModulesAndOthersStayControls() {
        let entries = OnlyControlCatalogBuilder.build(.init(
            controls: [tile(.darkMode, weight: 0), tile(.radioStation, weight: 1), tile(.spotify, weight: 2)],
            mixer: nil, isBrightnessAvailable: false))
        let ids = entries.map(\.id)
        #expect(ids.contains("control.switch.\(SwitchType.darkMode.legacyIdentifier)"))
        #expect(ids.contains("media.radio"))
        #expect(ids.contains("media.spotify"))
        #expect(!ids.contains("control.switch.\(SwitchType.radioStation.legacyIdentifier)"))
        let radio = entries.first { $0.id == "media.radio" }
        #expect(radio?.legacyOrderKey == "switch-\(SwitchType.radioStation.legacyIdentifier)")
        #expect(radio?.defaultWeight == 1)
    }

    @Test(arguments: OnlyControlMediaSource.allCases)
    func everyPlayerSwitchMapsToItsMediaModule(source: OnlyControlMediaSource) {
        let entries = OnlyControlCatalogBuilder.build(.init(
            controls: [tile(source.switchType, weight: 3)], mixer: nil, isBrightnessAvailable: false))
        #expect(entries.first?.kind == .mediaPlayer(source))
    }

    @Test func controlEntriesCarryTileTitleIconAndWeight() throws {
        let entries = OnlyControlCatalogBuilder.build(.init(controls: [tile(.darkMode, weight: 7)], mixer: nil, isBrightnessAvailable: false))
        let entry = try #require(entries.first)
        #expect(entry.kind == .control(.init(unit: .builtIn, id: String(SwitchType.darkMode.legacyIdentifier))))
        #expect(entry.title == "\(SwitchType.darkMode)")
        #expect(entry.iconData == Data([1]))
        #expect(entry.defaultWeight == 7)
        #expect(entry.legacyOrderKey == "switch-\(SwitchType.darkMode.legacyIdentifier)")
    }

    @Test func nonNumericBuiltInIDsStayControls() {
        let odd = ControlItemViewState(id: "not-a-number", title: "Odd", iconData: Data(), controlType: .Switch)
        let ids = OnlyControlCatalogBuilder.build(.init(controls: [odd], mixer: nil, isBrightnessAvailable: false)).map(\.id)
        #expect(ids.contains("control.switch.not-a-number"))
    }

    @Test func shortcutsAndEvolutionsUseTheirLegacyPrefixes() {
        let shortcut = ControlItemViewState(id: "Morning", title: "Morning", iconData: Data(), controlType: .Button, unitType: .shortcuts)
        let evolution = ControlItemViewState(id: "E-1", title: "Evo", iconData: Data(), controlType: .Switch, unitType: .evolution)
        let entries = OnlyControlCatalogBuilder.build(.init(controls: [shortcut, evolution], mixer: nil, isBrightnessAvailable: false))
        let legacyKeys = entries.compactMap(\.legacyOrderKey)
        #expect(legacyKeys.contains("shortcuts-Morning"))
        #expect(legacyKeys.contains("evolution-E-1"))
        #expect(entries.map(\.id).contains("control.shortcut.Morning"))
        #expect(entries.map(\.id).contains("control.evolution.E-1"))
    }

    @Test func controlsComeFirstInInputOrder() {
        let entries = OnlyControlCatalogBuilder.build(.init(
            controls: [tile(.mute, weight: 5), tile(.darkMode, weight: 1)], mixer: nil, isBrightnessAvailable: false))
        #expect(entries.prefix(2).map(\.id) == [
            "control.switch.\(SwitchType.mute.legacyIdentifier)",
            "control.switch.\(SwitchType.darkMode.legacyIdentifier)",
        ])
    }

    @Test func optionalModulesFollowAvailability() {
        let none = OnlyControlCatalogBuilder.build(.init(controls: [], mixer: nil, isBrightnessAvailable: false)).map(\.id)
        #expect(!none.contains("brightness"))
        #expect(!none.contains("mixer.system"))
        #expect(none.contains("usage.claude"))
        #expect(none.contains("usage.codex"))
        #expect(["status.cpu", "status.gpu", "status.memory", "status.disk", "status.network"].allSatisfy(none.contains))

        let all = OnlyControlCatalogBuilder.build(.init(
            controls: [],
            mixer: .init(apps: [.init(bundleID: "com.spotify.client", name: "Spotify", iconData: nil)]),
            isBrightnessAvailable: true)).map(\.id)
        #expect(all.contains("brightness"))
        #expect(all.contains("mixer.system"))
        #expect(all.contains("mixer.app.com.spotify.client"))
    }

    @Test(arguments: [true, false])
    func menuBarSpacingIsAlwaysAvailable(isBrightnessAvailable: Bool) throws {
        let entries = OnlyControlCatalogBuilder.build(.init(
            controls: [], mixer: nil, isBrightnessAvailable: isBrightnessAvailable))
        let matches = entries.filter { $0.id == "menuBarSpacing" }
        #expect(matches.count == 1)
        let entry = try #require(matches.first)
        #expect(entry.kind == .menuBarSpacing)
        #expect(entry.legacyOrderKey == nil)
    }

    @Test func enabledMixerWithoutAppsStillOffersSystemVolume() {
        let ids = OnlyControlCatalogBuilder.build(.init(controls: [], mixer: .init(apps: []), isBrightnessAvailable: false)).map(\.id)
        #expect(ids.contains("mixer.system"))
        #expect(!ids.contains { $0.hasPrefix("mixer.app.") })
    }

    @Test func mixerAppEntriesUseTheAppNameAndIcon() throws {
        let icon = Data([9, 9])
        let entries = OnlyControlCatalogBuilder.build(.init(
            controls: [], mixer: .init(apps: [.init(bundleID: "a", name: "App A", iconData: icon)]), isBrightnessAvailable: false))
        let app = try #require(entries.first { $0.id == "mixer.app.a" })
        #expect(app.title == "App A")
        #expect(app.iconData == icon)
        #expect(app.legacyOrderKey == nil)
    }

    @Test func duplicateMixerAppsAreCollapsed() {
        let app = OnlyControlCatalogInput.MixerApp(bundleID: "a", name: "A", iconData: nil)
        let ids = OnlyControlCatalogBuilder.build(.init(controls: [], mixer: .init(apps: [app, app]), isBrightnessAvailable: false)).map(\.id)
        #expect(ids.filter { $0 == "mixer.app.a" }.count == 1)
    }

    @Test func everyEntryIDIsUnique() {
        let entries = OnlyControlCatalogBuilder.build(.init(
            controls: [tile(.darkMode, weight: 0), tile(.backNoises, weight: 1), tile(.applemusic, weight: 2)],
            mixer: .init(apps: [.init(bundleID: "a", name: "A", iconData: nil)]),
            isBrightnessAvailable: true))
        #expect(Set(entries.map(\.id)).count == entries.count)
    }

    @Test func optInModulesAreNotAutoIncluded() {
        let entries = OnlyControlCatalogBuilder.build(.init(controls: [], mixer: .init(apps: []), isBrightnessAvailable: true))
        #expect(entries.allSatisfy { !$0.kind.isAutoIncluded })
    }

    @Test func batteryNeedsABatteryAndAPlacedModuleSurvivesWithoutOne() {
        func catalog(_ hasBattery: Bool) -> [OnlyControlCatalogEntry] {
            OnlyControlCatalogBuilder.build(.init(controls: [], mixer: nil, isBrightnessAvailable: false, hasInternalBattery: hasBattery))
        }
        #expect(catalog(true).map(\.id).contains("status.battery"))
        #expect(catalog(false).map(\.id).contains("status.battery") == false)
        let layout = OnlyControlLayout(entries: [.init(id: "status.battery", size: .small)])
        #expect(layout.resolved(catalog: catalog(false)).isEmpty)
        #expect(layout.resolved(catalog: catalog(true)).map(\.id) == ["status.battery"])
    }

    // MARK: Home Assistant

    private func catalog(homeAssistant: [OnlyControlCatalogInput.HomeAssistantItem]?) -> [OnlyControlCatalogEntry] {
        OnlyControlCatalogBuilder.build(.init(
            controls: [], mixer: nil, isBrightnessAvailable: false, homeAssistant: homeAssistant))
    }

    @Test func homeAssistantEntriesCarryTitleSymbolAndOffer() {
        let entries = catalog(homeAssistant: [
            .init(entityID: "switch.pump", title: "Pump", symbolName: "power", isOffered: true),
            .init(entityID: "light.gone", title: "Gone", symbolName: "lightbulb", isOffered: false),
        ]).filter { $0.kind.category == .homeAssistant }
        #expect(entries == [
            .init(kind: .homeAssistant(entityID: "switch.pump"), title: "Pump", symbolName: "power", iconData: nil,
                  legacyOrderKey: nil, defaultWeight: 0, isOffered: true),
            .init(kind: .homeAssistant(entityID: "light.gone"), title: "Gone", symbolName: "lightbulb", iconData: nil,
                  legacyOrderKey: nil, defaultWeight: 0, isOffered: false),
        ])
    }

    @Test(arguments: [nil, []] as [[OnlyControlCatalogInput.HomeAssistantItem]?])
    func withoutAServerOrEntitiesThereIsNoHomeAssistantCategory(items: [OnlyControlCatalogInput.HomeAssistantItem]?) {
        let state = OnlyControlLayoutFeature.State(storage: .loaded, catalog: catalog(homeAssistant: items))
        #expect(state.gallery.isEmpty == false)
        #expect(state.gallery.contains { $0.category == .homeAssistant } == false)
    }

    @Test func everyOtherModuleIsOffered() {
        let entries = OnlyControlCatalogBuilder.build(.init(
            controls: [tile(.darkMode, weight: 0)], mixer: .init(apps: []), isBrightnessAvailable: true, hasInternalBattery: true))
        #expect(entries.allSatisfy { $0.isOffered })
    }
}
