import Foundation
import Testing
@testable import OnlyRemoteFeature

struct RemoteTabConfigurationTests {
    @Test func defaultsShowEveryTabInOrder() {
        #expect(RemoteTabConfiguration().visiblePages == [.customize, .controls, .trackpad, .systemMonitor, .soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .codexUsage, .claudeUsage, .aphrodite])
        #expect(RemoteAppPage.allCases == RemoteTabConfiguration().visiblePages)
    }

    @Test func controlsCannotBeHidden() {
        var configuration = RemoteTabConfiguration()
        configuration.setVisibility(false, for: .controls)
        #expect(configuration.isVisible(.controls))
        #expect(configuration == RemoteTabConfiguration())
        #expect(RemoteAppPage.allCases.filter(\.isAlwaysVisible) == [.controls])
    }

    @Test func optionalTabsCanBeHidden() {
        var configuration = RemoteTabConfiguration()
        for page in RemoteAppPage.allCases where !page.isAlwaysVisible {
            configuration.setVisibility(false, for: page)
            #expect(configuration.isVisible(page) == false)
        }
        #expect(configuration.visiblePages == [.controls])
    }

    @Test func plusPages() {
        #expect(RemoteAppPage.allCases.filter(\.requiresPlus) == [.soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .aphrodite])
    }

    @Test func everyPageHasExactlyOneTabIcon() {
        for page in RemoteAppPage.allCases {
            #expect((page.tabSymbol == nil) != (page.tabImageName == nil), "\(page)")
        }
    }

    @Test func preferencesRoundTripAndDefaultNewKeysToVisible() throws {
        let suite = "RemoteTabConfigurationTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: "tabs.showsCodexUsage")
        var seed = RemoteTabPreferencesClient.preferenceSeed(defaults: defaults)
        #expect(seed.showsSoundMixer && seed.showsBrightness && seed.showsMenuBarSpacing && seed.showsHomeAssistant && seed.showsScreenshots && seed.showsAphrodite)
        #expect(seed.showsCodexUsage == false)
        seed.setVisibility(false, for: .brightness)
        seed.setVisibility(false, for: .soundMixer)
        seed.setVisibility(false, for: .screenshots)
        seed.setVisibility(false, for: .aphrodite)
        seed.setVisibility(false, for: .trackpad)
        RemoteTabPreferencesClient.save(seed, defaults: defaults)
        #expect(defaults.object(forKey: "tabs.showsBrightness") as? Bool == false)
        #expect(defaults.object(forKey: "tabs.showsSoundMixer") as? Bool == false)
        #expect(defaults.object(forKey: "tabs.showsScreenshots") as? Bool == false)
        #expect(defaults.object(forKey: "tabs.showsAphrodite") as? Bool == false)
        #expect(defaults.object(forKey: "tabs.showsTrackpad") as? Bool == false)
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults) == seed)
    }

    @Test func screenshotsIsHideablePlusTabAfterHomeAssistant() {
        var configuration = RemoteTabConfiguration()
        #expect(configuration.visiblePages == [.customize, .controls, .trackpad, .systemMonitor, .soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .codexUsage, .claudeUsage, .aphrodite])
        #expect(RemoteAppPage.screenshots.requiresPlus)
        #expect(RemoteAppPage.screenshots.tabSymbol == "photo.on.rectangle.angled")
        #expect(RemoteAppPage.screenshots.tabImageName == nil)
        configuration.setVisibility(false, for: .screenshots)
        #expect(configuration.isVisible(.screenshots) == false)
        #expect(configuration.showsScreenshots == false)
        #expect(configuration.visiblePages.contains(.screenshots) == false)
    }

    @Test func menuBarSpacingIsHideablePlusTabAndPersists() throws {
        #expect(RemoteAppPage.menuBarSpacing.requiresPlus)
        #expect(RemoteAppPage.menuBarSpacing.isAlwaysVisible == false)
        #expect(RemoteAppPage.menuBarSpacing.tabSymbol == "arrow.left.and.right.square")
        #expect(RemoteAppPage.menuBarSpacing.tabImageName == nil)

        let suite = "RemoteTabConfigurationTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Existing users have no key yet: the tab appears.
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults).showsMenuBarSpacing)
        var configuration = RemoteTabConfiguration()
        configuration.setVisibility(false, for: .menuBarSpacing)
        #expect(configuration.showsMenuBarSpacing == false)
        #expect(configuration.visiblePages.contains(.menuBarSpacing) == false)
        RemoteTabPreferencesClient.save(configuration, defaults: defaults)
        // Persistence contract: the key must never be renamed.
        #expect(defaults.object(forKey: "tabs.showsMenuBarSpacing") as? Bool == false)
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults) == configuration)
    }

    @Test func homeAssistantIsHideablePlusTabAndPersists() throws {
        #expect(RemoteAppPage.homeAssistant.requiresPlus)
        #expect(RemoteAppPage.homeAssistant.isAlwaysVisible == false)
        #expect(RemoteAppPage.homeAssistant.tabSymbol == "house")
        #expect(RemoteAppPage.homeAssistant.tabImageName == nil)

        let suite = "RemoteTabConfigurationTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Existing users have no key yet: the tab appears.
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults).showsHomeAssistant)
        var configuration = RemoteTabConfiguration()
        configuration.setVisibility(false, for: .homeAssistant)
        #expect(configuration.showsHomeAssistant == false)
        #expect(configuration.visiblePages.contains(.homeAssistant) == false)
        RemoteTabPreferencesClient.save(configuration, defaults: defaults)
        // Persistence contract: the key must never be renamed.
        #expect(defaults.object(forKey: "tabs.showsHomeAssistant") as? Bool == false)
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults) == configuration)
    }

    @Test func customizeIsFirstFreeAndHideable() throws {
        #expect(RemoteAppPage.allCases.first == .customize)
        #expect(RemoteAppPage.customize.requiresPlus == false)
        #expect(RemoteAppPage.customize.isAlwaysVisible == false)
        #expect(RemoteAppPage.customize.tabSymbol == "square.grid.2x2")
        #expect(RemoteAppPage.customize.tabImageName == nil)
        var configuration = RemoteTabConfiguration()
        #expect(configuration.showsCustomize)
        #expect(configuration.visiblePages.first == .customize)
        configuration.setVisibility(false, for: .customize)
        #expect(configuration.isVisible(.customize) == false)
        #expect(configuration.showsCustomize == false)
        #expect(configuration.visiblePages.first == .controls)

        let suite = "RemoteTabConfigurationTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Existing users have no key yet: Customize appears.
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults).showsCustomize)
        RemoteTabPreferencesClient.save(configuration, defaults: defaults)
        // Persistence contract: the key must never be renamed.
        #expect(defaults.object(forKey: "tabs.showsCustomize") as? Bool == false)
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults) == configuration)
    }

    @Test func screenshotsPreferencePersists() throws {
        let suite = "RemoteTabConfigurationTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults).showsScreenshots)
        var configuration = RemoteTabConfiguration()
        configuration.showsScreenshots = false
        RemoteTabPreferencesClient.save(configuration, defaults: defaults)
        #expect(defaults.object(forKey: "tabs.showsScreenshots") as? Bool == false)
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults).showsScreenshots == false)
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults) == configuration)
    }
}
