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

    @Test("Relaunching for the permission turns original icons on once it is granted", arguments: [true, false])
    func relaunchFinishesOptIn(granted: Bool) {
        settings.style = "secondRow"
        let model = makeModel()
        model.showLiveMenuBarIcons = true
        #expect(settings.relaunches == 0)
        model.relaunchForScreenRecording()
        #expect(settings.relaunches == 1)
        #expect(settings.pending)
        #expect(!settings.enabled)

        settings.granted = granted
        settings.client.finishRelaunch()
        #expect(settings.enabled == granted)
        #expect(!settings.pending)

        // A later grant for another feature must not turn the icons on.
        settings.enabled = false
        settings.granted = true
        settings.client.finishRelaunch()
        #expect(!settings.enabled)
        #expect(settings.requests == 1)
    }

    @Test("A relaunch that cannot start leaves nothing pending")
    func failedRelaunch() {
        settings.style = "secondRow"
        settings.canRelaunch = false
        makeModel().relaunchForScreenRecording()
        #expect(settings.relaunches == 1)
        #expect(!settings.pending)
    }

    @Test("A normal launch does not turn original icons on")
    func normalLaunch() {
        settings.granted = true
        settings.client.finishRelaunch()
        #expect(!settings.enabled)
    }

    @Test("The helper opens the app only after the old process has exited", .timeLimit(.minutes(1)))
    func helperWaitsForExit() async throws {
        let old = Process()
        old.executableURL = URL(filePath: "/bin/sleep")
        old.arguments = ["30"]
        try old.run()
        defer { if old.isRunning { old.terminate() } }

        let path = "/Applications/Only $(Switch) \"Test\".app"
        let output = Pipe()
        let helper = AppRelauncher.helper(
            waitingFor: old.processIdentifier, opening: URL(filePath: path), with: "/bin/echo"
        )
        helper.standardOutput = output
        try helper.run()
        try await Task.sleep(for: .seconds(1))
        #expect(helper.isRunning)

        old.terminate()
        let data = try await Task.detached { try output.fileHandleForReading.readToEnd() }.value
        #expect(String(decoding: data ?? Data(), as: UTF8.self) == path + "\n")
    }

    /// `terminate` waits in a nested run loop for a main-actor task, so it must not start inside one.
    @Test("Quitting for a relaunch leaves the main queue free", .timeLimit(.minutes(1)))
    @MainActor func relaunchLeavesTheMainQueue() async {
        let answered = await withCheckedContinuation { continuation in
            AppRelauncher.onRunLoop {
                var answered = false
                Task { @MainActor in answered = true }
                let end = Date(timeIntervalSinceNow: 5)
                while !answered, Date() < end { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) }
                continuation.resume(returning: answered)
            }
        }
        #expect(answered)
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
        #expect(!UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.enableLiveMenuBarIconsAfterRelaunch))
    }
}

@MainActor
private final class SettingsSpy {
    var style = "inline"
    var enabled = false
    var granted = false
    var requests = 0
    var pending = false
    var canRelaunch = true
    var relaunches = 0

    var client: MenuBarIconSettingsClient {
        MenuBarIconSettingsClient(
            style: { self.style },
            setStyle: { self.style = $0 },
            liveIcons: { self.enabled },
            setLiveIcons: { self.enabled = $0 },
            requestScreenRecording: {
                self.requests += 1
                return self.granted
            },
            hasScreenRecording: { self.granted },
            enablesAfterRelaunch: { self.pending },
            setEnablesAfterRelaunch: { self.pending = $0 },
            relaunch: {
                self.relaunches += 1
                return self.canRelaunch
            }
        )
    }
}
