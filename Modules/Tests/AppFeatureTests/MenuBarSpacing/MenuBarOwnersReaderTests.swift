import Foundation
import MenuBarSpacing
import Testing
@testable import AppFeature

struct MenuBarOwnersReaderTests {
    private static let own = "com.example.OnlySwitch"

    private func app(
        _ name: String, bundleID: String? = nil, pid: Int32 = 10, launched: TimeInterval = 1_000,
        path: String? = "/Applications/Example.app", bundleExists: Bool = true, hasDockIcon: Bool = false
    ) -> MenuBarOwnersReader.RunningApp {
        .init(
            bundleID: bundleID ?? "com.example.\(name)", name: name, pid: pid,
            launchDate: Date(timeIntervalSince1970: launched),
            bundleURL: path.map { URL(fileURLWithPath: $0, isDirectory: true) },
            bundleExists: bundleExists, hasDockIcon: hasDockIcon
        )
    }

    private func classify(
        _ apps: [MenuBarOwnersReader.RunningApp], history: MenuBarSpacingHistory = .init(initial: 16), saved: Int = 16
    ) -> MenuBarSpacingOwners {
        MenuBarOwnersReader.classify(apps, history: history, saved: saved, own: Self.own)
    }

    @Test func thirdPartyAppsAreListedByName() {
        let owners = classify([app("Zeta", pid: 1), app("Alpha", pid: 2), app("Mid", pid: 3)])
        #expect(owners.status == .complete)
        #expect(owners.apps.map(\.name) == ["Alpha", "Mid", "Zeta"])
        #expect(owners.apps.allSatisfy { $0.hasDockIcon == false })
        #expect(owners.manualNames.isEmpty)
    }

    @Test func dockIconIsMarked() {
        #expect(classify([app("Editor", hasDockIcon: true)]).apps.map(\.hasDockIcon) == [true])
    }

    @Test func idContainsBundlePidAndLaunchInMilliseconds() {
        let owners = classify([app("Tool", bundleID: "com.example.tool", pid: 42, launched: 1_000.25)])
        #expect(owners.apps.map(\.id) == ["com.example.tool|42|1000250"])
        #expect(owners.apps.map(\.bundleID) == ["com.example.tool"])
    }

    /// The input menu passes `MenuBarRowProcess.isEligible`, so it needs its own exclusion here.
    @Test(arguments: [
        "com.apple.finder", "com.apple.dock", "com.apple.controlcenter", "com.apple.MenuBarAgent",
        "com.apple.TextInputMenuAgent", "com.apple.Music",
    ])
    func appleAppsAreNeverListed(bundleID: String) {
        let owners = classify([app("System", bundleID: bundleID)])
        #expect(owners.apps.isEmpty)
        #expect(owners.manualNames.isEmpty)
    }

    @Test func onlySwitchIsNeverListed() {
        let owners = classify([app("OnlySwitch", bundleID: Self.own)])
        #expect(owners.apps.isEmpty)
        #expect(owners.manualNames.isEmpty)
    }

    @Test(arguments: [
        "/Applications/Host.app/Contents/Library/LoginItems/Helper.app",
        "/Applications/Host.app/Contents/Frameworks/Some.framework/Helper.app",
    ])
    func helperInsideAnotherAppMustBeRestartedByHand(path: String) {
        let owners = classify([app("Helper", path: path)])
        #expect(owners.apps.isEmpty)
        #expect(owners.manualNames == ["Helper"])
    }

    @Test func folderThatOnlyLooksLikeAnAppDoesNotMakeAHelper() {
        #expect(classify([app("Tool", path: "/Users/me/my.apps/Tool.app")]).apps.map(\.name) == ["Tool"])
    }

    @Test func appWithoutAUsableBundleMustBeRestartedByHand() {
        let owners = classify([
            app("NoURL", pid: 1, path: nil, bundleExists: false), app("Deleted", pid: 2, bundleExists: false),
        ])
        #expect(owners.apps.isEmpty)
        #expect(Set(owners.manualNames) == ["NoURL", "Deleted"])
    }

    @Test(arguments: ["io.tailscale.ipn.macsys", "io.tailscale.ipn.macos"])
    func tailscaleIsListedOnTheMac(bundleID: String) {
        #expect(classify([app("Tailscale", bundleID: bundleID)]).apps.map(\.bundleID) == [bundleID])
    }

    @Test func pendingComparesTheValueAtLaunchWithTheSavedOne() {
        var history = MenuBarSpacingHistory(initial: 16)
        history.record(8, at: Date(timeIntervalSince1970: 2_000))
        let apps = [app("New", pid: 1, launched: 3_000), app("Old", pid: 2, launched: 1_000)]
        #expect(classify(apps, history: history, saved: 8).apps.map(\.isPending) == [false, true])
        history.record(16, at: Date(timeIntervalSince1970: 4_000))
        #expect(classify(apps, history: history, saved: 16).apps.map(\.isPending) == [true, false])
    }
}

/// The live adapter cannot run in tests, so its source is checked for anything stronger than a polite quit.
struct MenuBarSpacingPoliteQuitTests {
    @Test(arguments: ["Sources/MenuBarSpacing", "Sources/AppFeature/Features/MenuBarSpacing"])
    func sourcesNeverForceQuit(folder: String) throws {
        let modules = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MenuBarSpacing
            .deletingLastPathComponent() // AppFeatureTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Modules
        let enumerator = try #require(FileManager.default.enumerator(
            at: modules.appending(path: folder), includingPropertiesForKeys: nil
        ))
        let files = enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(files.isEmpty == false)
        for file in files {
            let code = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n")
                .filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("//") == false }
                .joined(separator: "\n")
            for forbidden in [#"\bforceTerminate\b"#, #"\bkill(pg|all)?\b"#, #"\bSIG(KILL|TERM|INT|QUIT|HUP)\b"#] {
                #expect(
                    code.range(of: forbidden, options: .regularExpression) == nil,
                    "\(file.lastPathComponent) uses \(forbidden)"
                )
            }
        }
    }
}
