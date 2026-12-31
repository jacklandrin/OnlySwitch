import AppKit
import ApplicationServices
import Foundation
import MenuBarSpacing
import Testing
@testable import AppFeature

/// Pure decisions and a harmless shell script; no app is quit or opened.
struct MenuBarRestartableTests {
    /// Two instances are restarted: the one opened for the first must not count as the second coming back.
    @Test func anInstanceOpenedForAnotherOneIsNotARelaunch() {
        #expect(MenuBarRestartable.isRelaunched(oldPID: 11, before: [10, 11], now: [30], openedByUs: [30]) == false)
        #expect(MenuBarRestartable.isRelaunched(oldPID: 11, before: [10, 11], now: [30, 31], openedByUs: [30]))
    }

    @Test func idRoundTrips() throws {
        let id = MenuBarRestartable.id(bundleID: "com.example.tool", pid: 42, launchDate: .init(timeIntervalSince1970: 1_000.25))
        let parsed = try #require(MenuBarRestartable.parse(id))
        #expect(parsed.bundleID == "com.example.tool")
        #expect(parsed.pid == 42)
        #expect(MenuBarRestartable.parse("com.example.tool") == nil)
        #expect(MenuBarRestartable.parse("a|b|1") == nil)
        #expect(MenuBarRestartable.parse("a|-1|1") == nil)
    }

    @Test func translocatedBundlesCannotBeReopened() {
        let moved = URL(fileURLWithPath: "/private/var/folders/x/T/AppTranslocation/1234/d/Tool.app")
        #expect(MenuBarRestartable.canReopen(moved) == false)
        #expect(MenuBarRestartable.canReopen(URL(fileURLWithPath: "/Applications/Tool.app")))
        let owners = MenuBarOwnersReader.classify(
            [.init(bundleID: "com.example.tool", name: "Tool", pid: 1, launchDate: .now, bundleURL: moved,
                   bundleExists: true, hasDockIcon: false)],
            history: .init(initial: 16), saved: 16, own: nil
        )
        #expect(owners.apps.isEmpty)
        #expect(owners.manualNames == ["Tool"])
    }

    @Test(arguments: [
        ([10] as [pid_t], [] as [pid_t], false, false),  // exited, nothing else
        ([10], [11], true, false),                       // relaunched by itself
        ([10, 12], [12], false, true),                   // another instance was there before
        ([10, 12], [12, 13], true, true),
    ])
    func onlyANewProcessCountsAsRelaunched(before: [pid_t], now: [pid_t], relaunched: Bool, others: Bool) {
        #expect(MenuBarRestartable.isRelaunched(oldPID: 10, before: Set(before), now: Set(now)) == relaunched)
        #expect(MenuBarRestartable.hadOtherInstance(oldPID: 10, before: Set(before)) == (before.count > 1))
        _ = others
    }

    @Test func careAndExclusionsAreAppliedWhenListing() {
        func app(_ bundleID: String) -> MenuBarOwnersReader.RunningApp {
            .init(bundleID: bundleID, name: bundleID, pid: 1, launchDate: .now,
                  bundleURL: URL(fileURLWithPath: "/Applications/A.app"), bundleExists: true, hasDockIcon: false)
        }
        let owners = MenuBarOwnersReader.classify(
            [app("com.wireguard.macos"), app("eu.exelban.Stats"), app("com.example.OnlySwitch.helper")],
            history: .init(initial: 16), saved: 16, own: "com.example.OnlySwitch"
        )
        #expect(owners.apps.map(\.bundleID) == ["com.wireguard.macos", "eu.exelban.Stats"])
        #expect(owners.apps.map(\.needsCare) == [true, false])
    }

    @Test func prohibitedAppsAreNotAsked() {
        #expect(MenuBarOwnersReader.isCandidate(.prohibited) == false)
        #expect(MenuBarOwnersReader.isCandidate(.accessory))
        #expect(MenuBarOwnersReader.isCandidate(.regular))
    }

    @Test func onlyASlowFailureCountsAsUnanswered() {
        #expect(MenuBarOwnersReader.isUnanswered(.cannotComplete, after: .milliseconds(200)))
        #expect(MenuBarOwnersReader.isUnanswered(.cannotComplete, after: .milliseconds(1)) == false)
        #expect(MenuBarOwnersReader.isUnanswered(.noValue, after: .milliseconds(200)) == false)
    }

    /// The helper gets its values as arguments, waits for the process and only then opens.
    @Test func handoverOpensOnlyExitedApps() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "handover-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = folder.appending(path: "log")
        let opener = folder.appending(path: "opener")
        try "#!/bin/sh\necho \"$@\" >> '\(log.path)'\n".write(to: opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: opener.path)

        let hostile = URL(fileURLWithPath: "/nowhere/$(touch PWNED) 'x\".app")
        let still = URL(fileURLWithPath: "/nowhere/Still.app")
        let process = MenuBarRestartable.handoverHelper(
            [.init(pid: 999_999, bundle: hostile, newInstance: true),
             .init(pid: ProcessInfo.processInfo.processIdentifier, bundle: still, newInstance: false)],
            opener: opener.path, attempts: 2
        )
        #expect(process.arguments?.contains(hostile.path(percentEncoded: false)) == true)
        #expect(process.arguments?[1].contains("PWNED") == false)
        try process.run()
        process.waitUntilExit()
        let lines = try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(lines == ["-g -j -n \(hostile.path(percentEncoded: false))"])
    }
}
