import ConcurrencyExtras
import Foundation
import ScreenGuide
import Testing
@testable import AppFeature

/// With a made-up Mac: nothing here opens, quits or looks at a real app.
@MainActor
struct ScreenGuideAppsClientTests {
    private typealias System = ScreenGuideAppsSystem

    private final class Mac: Sendable {
        let installed = LockIsolated<[System.Installed]>([])
        let running = LockIsolated<[System.Running]>([])
        let defaults = LockIsolated<[String: URL]>([:])
        let atURL = LockIsolated<[URL: String]>([:])
        let calls = LockIsolated<[String]>([])
        let quits = LockIsolated(true)
        let accepts = LockIsolated(true)
        let launchFails = LockIsolated(false)

        func client() -> ScreenGuideAppsClient {
            .live(system: System(
                installed: { self.installed.value },
                read: { url in System.Installed(bundleID: self.atURL.value[url] ?? "", url: url, title: "Read", names: ["Read"]) },
                running: { self.running.value },
                defaultURL: { self.defaults.value[$0] },
                bundleID: { self.atURL.value[$0] },
                launch: { url in
                    if self.launchFails.value { throw CancellationError() }
                    self.calls.withValue { $0.append("launch \(url.path)") }
                },
                terminate: { app in
                    self.calls.withValue { $0.append("terminate \(app.process.pid)") }
                    if self.quits.value { self.running.withValue { $0.removeAll { $0 == app } } }
                    return self.accepts.value
                },
                ownBundleID: "own"
            ), clock: ImmediateTestClock())
        }
    }

    /// Never waits.
    private struct ImmediateTestClock: Clock {
        struct Instant: InstantProtocol {
            var offset: Duration = .zero
            func advanced(by duration: Duration) -> Self { Self(offset: offset + duration) }
            func duration(to other: Self) -> Duration { other.offset - offset }
            static func < (a: Self, b: Self) -> Bool { a.offset < b.offset }
        }
        var now: Instant { Instant() }
        var minimumResolution: Duration { .zero }
        func sleep(until deadline: Instant, tolerance: Duration?) async throws { try Task.checkCancellation(); await Task.yield() }
    }

    private nonisolated func url(_ name: String, in folder: String = "/Fake") -> URL { URL(fileURLWithPath: "\(folder)/\(name).app") }
    private nonisolated func installed(_ id: String, in folder: String = "/Fake") -> System.Installed {
        System.Installed(bundleID: id, url: url(id, in: folder), title: id.uppercased(), names: [id, folder])
    }
    private nonisolated func running(_ id: String, _ pid: Int32 = 5, in folder: String = "/Fake", launched: TimeInterval = 1) -> System.Running {
        System.Running(
            bundleID: id, url: url(id, in: folder), title: "R\(id)",
            process: ScreenGuideAppProcess(pid: pid, launchDate: Date(timeIntervalSince1970: launched))
        )
    }

    @Test func installedAndRunningAppsBecomeOneList() async throws {
        let mac = Mac()
        mac.installed.setValue([installed("a"), installed("a", in: "/Other"), installed("b"), installed("com.apple.finder")])
        mac.defaults.setValue(["a": url("a", in: "/Other")])
        mac.running.setValue([running("b", 5, in: "/Elsewhere"), running("c", 6), running("com.apple.finder", 7), running("own", 8)])
        let apps = Dictionary(uniqueKeysWithValues: await mac.client().candidates().map { ($0.bundleID, $0) })
        #expect(apps.count == 5)
        // LaunchServices decides between two copies.
        #expect(apps["a"]?.url == url("a", in: "/Other") && apps["a"]?.process == nil && apps["a"]?.canQuit == true)
        // The copy that runs is the one to bring forward.
        #expect(apps["b"]?.url == url("b", in: "/Elsewhere") && apps["b"]?.process?.pid == 5)
        #expect(apps["b"]?.names.contains("b") == true && apps["b"]?.names.contains("Rb") == true)
        // Running from an unusual place.
        #expect(apps["c"]?.names == ["Read", "Rc"] && apps["c"]?.title == "Rc")
        #expect(apps["com.apple.finder"]?.canQuit == false && apps["own"]?.canQuit == false)
    }

    private nonisolated func app(_ running: System.Running) -> ScreenGuideApp {
        ScreenGuideApp(bundleID: running.bundleID, url: running.url!, title: running.title, names: [], process: running.process)
    }

    @Test func openingUsesTheRunningCopyAndReportsFailures() async {
        let mac = Mac(), target = ScreenGuideApp(bundleID: "a", url: url("a"), title: "A", names: [])
        mac.atURL.setValue([url("a"): "a", url("a", in: "/Other"): "a"])
        #expect(await mac.client().open(target) == .opened)
        mac.running.setValue([running("a", in: "/Other")])
        #expect(await mac.client().open(target) == .opened)
        #expect(mac.calls.value == ["launch /Fake/a.app", "launch /Other/a.app"])
        mac.launchFails.setValue(true)
        #expect(await mac.client().open(target) == .openFailed)
    }

    @Test func somethingElseAtTheSamePlaceIsNotOpened() async {
        let mac = Mac()
        mac.atURL.setValue([url("a"): "b"])
        #expect(await mac.client().open(ScreenGuideApp(bundleID: "a", url: url("a"), title: "A", names: [])) == .openFailed)
        #expect(mac.calls.value.isEmpty)
    }

    @Test func quittingWaitsUntilTheAppIsGone() async {
        let mac = Mac(), a = running("a")
        mac.running.setValue([a])
        #expect(await mac.client().quit(app(a)) == .didQuit)
        #expect(mac.calls.value == ["terminate 5"])
        #expect(await mac.client().quit(app(a)) == .notRunning)
        #expect(mac.calls.value == ["terminate 5"])
    }

    @Test func anAppThatStaysIsAskedOnlyOnce() async {
        let mac = Mac(), a = running("a")
        mac.running.setValue([a])
        mac.quits.setValue(false)
        #expect(await mac.client().quit(app(a)) == .stillOpen)
        #expect(mac.calls.value == ["terminate 5"])
        mac.accepts.setValue(false)
        #expect(await mac.client().quit(app(a)) == .quitFailed)
    }

    @Test func aSecondCopyThatStaysIsNotCalledQuit() async {
        let mac = Mac(), a = running("a")
        mac.running.setValue([a, running("a", 6)])
        #expect(await mac.client().quit(app(a)) == .stillOpen)
        #expect(mac.calls.value == ["terminate 5"])
    }

    /// Quit and opened again, or another app with the same process number, since the user was asked.
    @Test func anotherLaunchIsNotQuit() async {
        let mac = Mac()
        mac.running.setValue([running("a", 5, launched: 2)])
        #expect(await mac.client().quit(app(running("a", 5, launched: 1))) == .quitFailed)
        mac.running.setValue([running("b", 5)])
        #expect(await mac.client().quit(app(running("a", 5))) == .notRunning)
        #expect(mac.calls.value.isEmpty)
    }

    @Test(arguments: ["com.apple.finder", "own"])
    func finderAndOnlySwitchAreNeverQuit(id: String) async {
        let mac = Mac(), excluded = running(id)
        mac.running.setValue([excluded])
        // `canQuit` is only data by the time it gets here.
        #expect(await mac.client().quit(app(excluded)) == .cannotQuit)
        #expect(mac.calls.value.isEmpty)
    }

    @Test func aCancelledTaskDoesNothing() async {
        let mac = Mac(), a = running("a")
        mac.running.setValue([a])
        mac.atURL.setValue([url("a"): "a"])
        let client = mac.client(), target = app(a)
        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = await client.open(target)
            _ = await client.quit(target)
        }.value
        #expect(mac.calls.value.isEmpty)
    }
}

/// Reads made-up app folders in a temporary directory.
struct ScreenGuideAppScannerTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("ScreenGuideAppScannerTests.\(UUID().uuidString)")

    private func write(_ value: Any, _ path: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0).write(to: url)
    }

    private func scanner(extras: [URL] = []) -> ScreenGuideAppScanner {
        ScreenGuideAppScanner(folders: [root], extras: { extras }, home: root)
    }

    @Test func namesInAllLanguagesAreRead() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(["CFBundleIdentifier": "tunes", "CFBundleName": "Tunes"], "Tunes 2.app/Contents/Info.plist")
        try write(["CFBundleDisplayName": "音乐"], "Tunes 2.app/Contents/Resources/zh_CN.lproj/InfoPlist.strings")
        try write(
            ["de": ["CFBundleName": "Musik"], "ja": ["CFBundleDisplayName": "ミュージック"], "LocProvenance": ["x": 1]],
            "Tunes 2.app/Contents/Resources/InfoPlist.loctable"
        )
        let strings = root.appendingPathComponent("Tunes 2.app/Contents/Resources/fr.lproj/InfoPlist.strings")
        try FileManager.default.createDirectory(at: strings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #"/* A comment */ CFBundleName = "Musique";"#.data(using: .utf16)!.write(to: strings)
        let found = await scanner().installed()
        #expect(found.count == 1)
        let app = try #require(found.first)
        #expect(app.bundleID == "tunes" && Set(app.names) == ["Tunes 2", "Tunes", "音乐", "Musik", "ミュージック", "Musique"])
        #expect(app.title == "Tunes 2")
    }

    @Test func foldersAreSearchedOneLevelDeepAndNeverInsideApps() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, id) in [("A", "a"), ("Folder/B", "b"), ("Folder/Deep/C", "c"), ("A.app/Contents/Resources/Installer", "d"), ("Extra/In/E", "e")] {
            try write(["CFBundleIdentifier": id], "\(path).app/Contents/Info.plist")
        }
        try write(["CFBundleIdentifier": "agent", "LSUIElement": true], "Agent.app/Contents/Info.plist")
        try write(["CFBundleIdentifier": "agent2", "LSUIElement": "1"], "Agent2.app/Contents/Info.plist")
        try write(["CFBundleIdentifier": "background", "LSBackgroundOnly": true], "Background.app/Contents/Info.plist")
        try write(["CFBundleName": "No identifier"], "Broken.app/Contents/Info.plist")
        try write(["CFBundleIdentifier": "mobile", "CFBundleDisplayName": "Mobile"], "Phone.app/WrappedBundle/Info.plist")
        let found = await scanner(extras: [root.appendingPathComponent("Extra/In/E.app")]).installed()
        #expect(Set(found.map(\.bundleID)) == ["a", "b", "e", "mobile"])
    }

    @Test func anUpdatedAppIsReadAgain() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let scanner = scanner()
        try write(["CFBundleIdentifier": "a", "CFBundleName": "Old"], "A.app/Contents/Info.plist")
        #expect(await scanner.installed().first?.names.contains("Old") == true)
        try write(["CFBundleIdentifier": "a", "CFBundleName": "New"], "A.app/Contents/Info.plist")
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: root.appendingPathComponent("A.app/Contents/Info.plist").path
        )
        #expect(await scanner.installed().first?.names.contains("New") == true)
        try FileManager.default.removeItem(at: root.appendingPathComponent("A.app"))
        #expect(await scanner.installed().isEmpty)
    }

    @Test func otherUsersFoldersAreLeftAlone() {
        let home = "/Users/me"
        #expect(ScreenGuideAppScanner.belongsToSomeoneElse("/Users/other/Applications/A.app", home: home))
        #expect(ScreenGuideAppScanner.belongsToSomeoneElse("/Users/me2/A.app", home: home))
        #expect(!ScreenGuideAppScanner.belongsToSomeoneElse("/Users/me/Applications/A.app", home: home))
        #expect(!ScreenGuideAppScanner.belongsToSomeoneElse("/Users/Shared/A.app", home: home))
        #expect(!ScreenGuideAppScanner.belongsToSomeoneElse("/Applications/A.app", home: home))
    }
}
