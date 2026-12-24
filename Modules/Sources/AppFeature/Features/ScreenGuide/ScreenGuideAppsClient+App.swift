import AppKit
import Extensions
import OSLog
import ScreenGuide

/// What the client needs from the Mac, so that tests can use a made-up one.
struct ScreenGuideAppsSystem: Sendable {
    struct Installed: Equatable, Sendable {
        var bundleID: String
        var url: URL
        var title: String
        var names: [String]
    }

    struct Running: Equatable, Sendable {
        var bundleID: String
        var url: URL?
        var title: String
        var process: ScreenGuideAppProcess
    }

    var installed: @Sendable () async -> [Installed]
    var read: @Sendable (URL) async -> Installed?
    /// Apps with a Dock icon, and OnlySwitch itself.
    var running: @MainActor @Sendable () -> [Running]
    /// The copy macOS uses when there are several.
    var defaultURL: @MainActor @Sendable (String) -> URL?
    var bundleID: @Sendable (URL) async -> String?
    var launch: @MainActor @Sendable (URL) async throws -> Void
    /// A normal request, which the app may refuse. There is deliberately no way to force it.
    var terminate: @MainActor @Sendable (Running) -> Bool
    var ownBundleID: String?

    /// Quitting these would take away the desktop or this feature.
    func neverQuits(_ bundleID: String) -> Bool { bundleID == ownBundleID || bundleID.lowercased() == "com.apple.finder" }
}

/// Opening and quitting are all that a question may do to an app from here. Adding anything else is a security decision: see
/// ARCHITECTURE.md, "Screen Guide".
extension ScreenGuideAppsClient {
    static let app = Self.live(system: .mac, clock: ContinuousClock())

    private static let checks = 20
    private static let checkInterval: Duration = .milliseconds(250)

    static func live(system: ScreenGuideAppsSystem, clock: any Clock<Duration>) -> Self {
        Self(
            candidates: { await candidates(system) },
            open: { app in
                // The copy that is running comes forward; another one would be started beside it.
                let running = await system.running().first { $0.bundleID == app.bundleID }
                let url = running?.url ?? app.url
                guard await system.bundleID(url) == app.bundleID, !Task.isCancelled else { return report(.openFailed, "open") }
                do {
                    try await system.launch(url)
                    return report(.opened, "open")
                } catch { return report(.openFailed, "open") }
            },
            quit: { app in
                // Everything is checked again: the app is only data by the time it gets here.
                guard !system.neverQuits(app.bundleID) else { return report(.cannotQuit, "quit") }
                let first = await MainActor.run { () -> ScreenGuideAppOutcome? in
                    let running = system.running().filter { $0.bundleID == app.bundleID }
                    guard !running.isEmpty else { return .notRunning }
                    // The same launch the user was asked about, and nobody has closed the panel since.
                    guard !Task.isCancelled, let target = running.first(where: { $0.process == app.process }), system.terminate(target)
                    else { return .quitFailed }
                    return nil
                }
                if let first { return report(first, "quit") }
                for _ in 0..<checks {
                    if await !system.running().contains(where: { $0.bundleID == app.bundleID }) { return report(.didQuit, "quit") }
                    guard (try? await clock.sleep(for: checkInterval)) != nil else { break }
                }
                return report(.stillOpen, "quit")
            }
        )
    }

    private static func report(_ outcome: ScreenGuideAppOutcome, _ operation: String) -> ScreenGuideAppOutcome {
        // Which app it was stays private.
        Logger.screenGuide.info("App \(operation, privacy: .public): \(String(describing: outcome), privacy: .public)")
        return outcome
    }

    /// One entry for each bundle identifier.
    private static func candidates(_ system: ScreenGuideAppsSystem) async -> [ScreenGuideApp] {
        let copies = Dictionary(grouping: await system.installed(), by: \.bundleID)
        let running = Dictionary(await system.running().map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
        var apps: [ScreenGuideApp] = []
        for (bundleID, copies) in copies {
            var chosen = copies[0]
            if copies.count > 1, let preferred = await system.defaultURL(bundleID)?.standardizedFileURL {
                chosen = copies.first { $0.url.standardizedFileURL == preferred } ?? chosen
            }
            let process = running[bundleID]
            apps.append(ScreenGuideApp(
                bundleID: bundleID, url: process?.url ?? chosen.url, title: chosen.title,
                names: chosen.names + (process.map { [$0.title] } ?? []), process: process?.process, canQuit: !system.neverQuits(bundleID)
            ))
        }
        for (bundleID, app) in running where copies[bundleID] == nil {
            guard let url = app.url else { continue }
            apps.append(ScreenGuideApp(
                bundleID: bundleID, url: url, title: app.title, names: (await system.read(url)?.names ?? []) + [app.title],
                process: app.process, canQuit: !system.neverQuits(bundleID)
            ))
        }
        return apps
    }
}

extension ScreenGuideAppsSystem {
    static let mac: Self = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders = ["/Applications", "/System/Applications", "/System/Library/CoreServices/Applications"].map { URL(fileURLWithPath: $0) }
        let scanner = ScreenGuideAppScanner(
            folders: folders + [home.appendingPathComponent("Applications")],
            // Safari lives on a volume of its own, and Finder in a folder full of helpers.
            extras: { ["com.apple.Safari", "com.apple.finder"].compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } },
            home: home
        )
        return Self(
            installed: { await scanner.installed() },
            read: { await scanner.read($0) },
            running: { runningApps().map(\.info) },
            defaultURL: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) },
            bundleID: { await scanner.read($0)?.bundleID },
            launch: { url in
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                if !app.isActive { app.activate() }
            },
            terminate: { target in runningApps().first { $0.info == target }?.app.terminate() ?? false },
            ownBundleID: Bundle.main.bundleIdentifier
        )
    }()

    @MainActor private static func runningApps() -> [(app: NSRunningApplication, info: Running)] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular || app.processIdentifier == ProcessInfo.processInfo.processIdentifier,
                  !app.isTerminated, let bundleID = app.bundleIdentifier else { return nil }
            return (app, Running(
                bundleID: bundleID, url: app.bundleURL, title: app.localizedName ?? "",
                process: ScreenGuideAppProcess(pid: app.processIdentifier, launchDate: app.launchDate)
            ))
        }
    }
}
