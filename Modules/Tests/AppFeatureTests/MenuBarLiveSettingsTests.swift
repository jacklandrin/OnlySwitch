import Dependencies
import Extensions
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct MenuBarLiveSettingsTests {
    private let settings = SettingsSpy()

    private func makeModel(major: Int = 27) -> HideMenubarIconsSettingVM {
        let client = settings.client
        return withDependencies {
            $0[MenuBarIconSettingsClient.self] = client
        } operation: {
            HideMenubarIconsSettingVM(operatingSystemMajorVersion: { major }, requestAccessibility: { true })
        }
    }

    @Test("Reading settings or enabling the second row never prompts for screen capture")
    func requiresSeparateOptIn() {
        let model = makeModel()
        #expect(!model.showLiveMenuBarIcons)
        model.showLiveMenuBarIcons = true
        #expect(!settings.enabled)
        model.usesSecondRow = true
        #expect(!model.showLiveMenuBarIcons)
        #expect(settings.requests == 0)
    }

    @Test("Only an explicit opt-in requests capture, with a retry after denial", arguments: [15, 26, 27])
    func deniedThenGranted(major: Int) {
        settings.style = "secondRow"
        let model = makeModel(major: major)
        model.showLiveMenuBarIcons = true
        #expect(model.needsScreenRecording)
        #expect(!model.showLiveMenuBarIcons)
        #expect(!settings.enabled)
        #expect(model.usesSecondRow)

        settings.granted = true
        model.showLiveMenuBarIcons = true
        #expect(!model.needsScreenRecording)
        #expect(model.showLiveMenuBarIcons)
        #expect(settings.enabled)
        model.showLiveMenuBarIcons = false
        #expect(!settings.enabled)
        #expect(settings.requests == 2)
    }

    @Test("Unsupported systems ignore the opt-in")
    func unsupportedSystem() {
        settings.style = "secondRow"
        let model = makeModel(major: 14)
        model.showLiveMenuBarIcons = true
        #expect(settings.requests == 0)
        #expect(!settings.enabled)
    }

    @Test("Screen capture consent is local to this Mac")
    func captureIsNotExported() {
        #expect(!UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.showLiveMenuBarIcons))
        #expect(!UserDefaults.Key.sharedExportableKeys.contains(UserDefaults.Key.showLiveMenuBarIcons))
    }
}

@MainActor
private final class SettingsSpy {
    var style = "inline"
    var enabled = false
    var granted = false
    var requests = 0

    var client: MenuBarIconSettingsClient {
        MenuBarIconSettingsClient(
            style: { self.style },
            setStyle: { self.style = $0 },
            liveIcons: { self.enabled },
            setLiveIcons: { self.enabled = $0 },
            requestScreenRecording: {
                self.requests += 1
                return self.granted
            }
        )
    }
}
