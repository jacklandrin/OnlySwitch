import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeGalleryCategoryTests {
    private let catalog = RemoteCustomizeCatalog(items: [
        .init(kind: .control(.darkMode), title: "Dark Mode", icon: .systemSymbol("moon")),
        .init(kind: .control(.init(kind: .evolution, value: "focus")), title: "Focus Evolution", icon: .systemSymbol("sparkles")),
        .init(kind: .control(.init(kind: .shortcut, value: "focus")), title: "Focus Shortcut", icon: .systemSymbol("command")),
        .init(kind: .systemVolume, title: "System Volume", icon: .systemSymbol("speaker")),
        .init(kind: .appVolume(appID: "music"), title: "Music", icon: .systemSymbol("music.note")),
        .init(kind: .brightness(displayID: 1), title: "Studio Display", icon: .systemSymbol("display")),
        .init(kind: .menuBarSpacing, title: "Menu Bar Spacing", icon: .systemSymbol("arrow.left.and.right.square")),
        .init(kind: .systemStatus(.cpu), title: "CPU", icon: .systemSymbol("cpu")),
        .init(kind: .agentUsage(.codex), title: "Codex", icon: .systemSymbol("gauge")),
        .init(kind: .homeAssistant(entityID: "light.desk_lamp"), title: "Desk Lamp", icon: .systemSymbol("lightbulb")),
    ])

    @Test func categoriesSeparateControlSourcesWithoutChangingModuleCategories() {
        #expect(RemoteCustomizeGalleryCategory.allCases == [
            .builtIn, .evolutions, .shortcuts, .soundMixer, .brightness, .menuBarSpacing, .systemStatus, .agentUsage, .homeAssistant,
        ])
        #expect(catalog.items(in: .builtIn, excluding: [], query: "").map(\.id) == ["control.builtIn.2"])
        #expect(catalog.items(in: .evolutions, excluding: [], query: "").map(\.id) == ["control.evolution.focus"])
        #expect(catalog.items(in: .shortcuts, excluding: [], query: "").map(\.id) == ["control.shortcut.focus"])
        #expect(catalog.items(in: .soundMixer, excluding: [], query: "").map(\.id) == ["mixer.system", "mixer.app.music"])
        #expect(catalog.items(in: .brightness, excluding: [], query: "").map(\.id) == ["brightness.1"])
        #expect(catalog.items(in: .menuBarSpacing, excluding: [], query: "").map(\.id) == ["menuBarSpacing"])
        #expect(catalog.items(in: .systemStatus, excluding: [], query: "").map(\.id) == ["status.cpu"])
        #expect(catalog.items(in: .agentUsage, excluding: [], query: "").map(\.id) == ["usage.codex"])
        #expect(catalog.items(in: .homeAssistant, excluding: [], query: "").map(\.id) == ["ha.light.desk_lamp"])
        #expect(RemoteCustomizeModuleCategory.allCases == [.controls, .soundMixer, .brightness, .menuBarSpacing, .systemStatus, .agentUsage, .homeAssistant])
    }

    @Test func searchIsTrimmedCaseInsensitiveAndConfinedToTheSelectedCategory() {
        #expect(catalog.items(in: .evolutions, excluding: [], query: "  FOCUS\n").map(\.id) == ["control.evolution.focus"])
        #expect(catalog.items(in: .shortcuts, excluding: [], query: "  FOCUS\n").map(\.id) == ["control.shortcut.focus"])
        #expect(catalog.items(in: .builtIn, excluding: [], query: "focus").isEmpty)
        #expect(catalog.items(in: .soundMixer, excluding: [], query: "music").map(\.id) == ["mixer.app.music"])
    }

    @Test func addingAnItemRemovesItFromItsCategoryWithoutHidingOtherSources() {
        let placed: Set<String> = ["mixer.system", "mixer.app.music", "control.builtIn.2"]
        #expect(catalog.items(in: .soundMixer, excluding: placed, query: "").isEmpty)
        #expect(catalog.items(in: .builtIn, excluding: placed, query: "").isEmpty)
        #expect(catalog.items(in: .systemStatus, excluding: placed, query: "").map(\.id) == ["status.cpu"])
        #expect(RemoteCustomizeGalleryCategory.allCases.count == 9)
    }

    @Test func onlySliderAndHomeAssistantCategoriesHavePlusRequirements() {
        #expect(RemoteCustomizeGalleryCategory.soundMixer.plusFeature == .soundMixer)
        #expect(RemoteCustomizeGalleryCategory.brightness.plusFeature == .brightness)
        #expect(RemoteCustomizeGalleryCategory.menuBarSpacing.plusFeature == .menuBarSpacing)
        #expect(RemoteCustomizeGalleryCategory.homeAssistant.plusFeature == .homeAssistant)
        for category in [RemoteCustomizeGalleryCategory.builtIn, .evolutions, .shortcuts, .systemStatus, .agentUsage] {
            #expect(category.plusFeature == nil)
        }
    }
}
