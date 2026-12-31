import AppKit
import Extensions
import MenuBarSpacing
import OSLog

/// The one owner of restart runs in the app.
enum MenuBarRestarts {
    @MainActor fileprivate static let apps = MenuBarRestartableApps()
    static let restarter = MenuBarAppRestarter(control: .live, clock: ContinuousClock())

    /// Before OnlySwitch quits: no further app is asked to quit, a reopen in progress is finished, and a
    /// detached helper takes over the apps that are not open again.
    @MainActor static func finishBeforeTermination() async {
        let owed = await restarter.prepareForTermination()
        let handover = apps.handover(owed)
        guard handover.isEmpty == false else { return }
        do {
            try MenuBarRestartable.handoverHelper(handover).run()
        } catch {
            Logger.app.error("Could not start the reopen helper: \(error.localizedDescription)")
        }
    }
}

extension MenuBarSpacingClient {
    /// The real effects.
    static let app: Self = {
        let preferences = MenuBarSpacingPreferenceStore.live()
        let reader = MenuBarOwnersReader()
        let restarter = MenuBarRestarts.restarter
        return Self(
            load: { await preferences.load() },
            save: { try await preferences.save($0) },
            scan: {
                let state = await preferences.state()
                return await reader.scan(history: state.history, saved: state.spacing)
            },
            apply: { await restarter.run($0) },
            relaunchOwnApp: { await AppRelauncher.relaunch() },
            openPermissionSettings: {
                _ = await MainActor.run { NSWorkspace.shared.open(AccessibilityPermissionPane.settingsURL) }
            },
            hasStoredOverride: { await preferences.hasStoredOverride() },
            reopen: { await restarter.reopen($0) }
        )
    }()
}

extension MenuBarSpacingPreferenceStore {
    /// The current host domain of the global preferences, which every app reads once at launch.
    static func live() -> MenuBarSpacingPreferenceStore {
        @Sendable func value(_ key: String, host: CFString) -> Int? {
            MenuBarSpacingPreferenceStore.number(CFPreferencesCopyValue(
                key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, host
            ))
        }
        return MenuBarSpacingPreferenceStore(
            read: { value($0, host: kCFPreferencesCurrentHost) },
            readAnyHost: { value($0, host: kCFPreferencesAnyHost) },
            write: { key, value in
                CFPreferencesSetValue(
                    key as CFString, value.map { $0 as CFNumber }, kCFPreferencesAnyApplication,
                    kCFPreferencesCurrentUser, kCFPreferencesCurrentHost
                )
            },
            synchronize: {
                CFPreferencesSynchronize(
                    kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost
                )
            },
            defaults: .standard,
            now: { Date() },
            ownLaunchDate: MenuBarRowProcess.launchDate(of: .current)
        )
    }
}

extension MenuBarAppControl {
    static let live = Self(
        canRestart: { await MenuBarRestarts.apps.canRestart($0) },
        terminate: { await MenuBarRestarts.apps.terminate($0) },
        isRunning: { await MenuBarRestarts.apps.isRunning($0) },
        reopen: { await MenuBarRestarts.apps.reopen($0) }
    )
}

/// Remembers each confirmed app's bundle, which can no longer be asked for once the process has exited.
@MainActor
private final class MenuBarRestartableApps {
    private struct Bundle {
        let bundleID: String
        let url: URL
        let pid: pid_t
        /// The processes of this bundle when the restart was confirmed.
        let pids: Set<pid_t>
    }

    private var bundles: [String: Bundle] = [:]
    private var openedPIDs: Set<pid_t> = []

    private func pids(of bundleID: String) -> Set<pid_t> {
        Set(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { !$0.isTerminated }.map(\.processIdentifier))
    }

    /// The process the id was made for, or `nil` when it is gone or the pid was reused.
    private func process(_ id: String) -> NSRunningApplication? {
        guard let parsed = MenuBarRestartable.parse(id),
              let app = NSRunningApplication(processIdentifier: parsed.pid), !app.isTerminated,
              let bundleID = app.bundleIdentifier, let launched = MenuBarRowProcess.launchDate(of: app),
              MenuBarRestartable.id(bundleID: bundleID, pid: parsed.pid, launchDate: launched) == id else { return nil }
        return app
    }

    func canRestart(_ id: String) -> Bool {
        guard let app = process(id), let bundleID = app.bundleIdentifier, let url = app.bundleURL,
              MenuBarOwnersReader.isExcluded(bundleID: bundleID, own: Foundation.Bundle.main.bundleIdentifier) == false,
              MenuBarRestartable.canReopen(url), FileManager.default.fileExists(atPath: url.path) else { return false }
        bundles[id] = Bundle(bundleID: bundleID, url: url, pid: app.processIdentifier, pids: pids(of: bundleID))
        return true
    }

    /// A polite quit request: the app may show a save dialog or refuse.
    func terminate(_ id: String) -> Bool {
        guard bundles[id] != nil, let app = process(id) else { return false }
        Logger.app.info("Asking \(app.localizedName ?? "", privacy: .private) to quit for the menu bar spacing")
        return app.terminate()
    }

    func isRunning(_ id: String) -> Bool {
        process(id) != nil
    }

    func handover(_ ids: [String]) -> [MenuBarRestartable.Handover] {
        ids.compactMap { id in
            bundles[id].map {
                .init(pid: $0.pid, bundle: $0.url,
                      newInstance: MenuBarRestartable.hadOtherInstance(oldPID: $0.pid, before: $0.pids))
            }
        }
    }

    private func isRelaunched(_ bundle: Bundle) -> Bool {
        MenuBarRestartable.isRelaunched(oldPID: bundle.pid, before: bundle.pids, now: pids(of: bundle.bundleID), openedByUs: openedPIDs)
    }

    func reopen(_ id: String) async -> Bool {
        guard let bundle = bundles[id] else { return false }
        // Some apps relaunch themselves, a moment after they exit; a second copy must not be opened.
        for _ in 0..<15 {
            if isRelaunched(bundle) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance =
            MenuBarRestartable.hadOtherInstance(oldPID: bundle.pid, before: bundle.pids)
        // An update may have moved the app.
        var urls = [bundle.url]
        if let registered = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle.bundleID),
           registered != bundle.url {
            urls.append(registered)
        }
        for url in urls where MenuBarRestartable.canReopen(url) && FileManager.default.fileExists(atPath: url.path) {
            do {
                let opened = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                openedPIDs.insert(opened.processIdentifier)
                Logger.app.info("Reopened \(url.lastPathComponent, privacy: .private)")
                return true
            } catch {
                Logger.app.error("Could not reopen \(url.lastPathComponent, privacy: .private): \(error.localizedDescription)")
            }
        }
        return false
    }
}
