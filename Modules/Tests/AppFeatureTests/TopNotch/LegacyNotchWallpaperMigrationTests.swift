import Foundation
import Testing
@testable import AppFeature

struct LegacyNotchWallpaperMigrationTests {
    private let appDirectory = URL(fileURLWithPath: "/Users/test/Library/Application Support/OnlySwitch")
    private var processed: URL { appDirectory.appendingPathComponent("processed/A.jpg") }
    private var cached: URL { appDirectory.appendingPathComponent("original/A.jpg") }
    private let userWallpaper = URL(fileURLWithPath: "/Users/test/Pictures/beach.jpg")

    private func makeMigration(existing: Set<String>) -> LegacyNotchWallpaperMigration {
        let suite = "LegacyNotchWallpaperMigrationTests.\(UUID().uuidString)"
        let store = TopNotchWallpaperStore(appDirectory: appDirectory, defaults: UserDefaults(suiteName: suite)!,
                                           fileExists: { existing.contains($0.path) })
        return LegacyNotchWallpaperMigration(store: store)
    }

    @Test("Restores only screens that show a processed wallpaper")
    func restoresProcessedScreens() {
        let migration = makeMigration(existing: [cached.path])
        let wallpapers = [1: processed, 2: userWallpaper]
        var applied: [Int: URL] = [:]

        let found = migration.run(screens: [1, 2], currentURL: { wallpapers[$0] },
                                  setURL: { url, screen in applied[screen] = url; return true })

        #expect(found)
        #expect(applied == [1: cached])
    }

    @Test("Tries the next candidate when setting one fails")
    func fallsThroughFailedCandidates() {
        let systemDefault = TopNotchWallpaperStore.systemDefaultWallpaper
        let migration = makeMigration(existing: [cached.path, systemDefault.path])
        var attempts: [URL] = []

        let found = migration.run(screens: [1], currentURL: { _ in processed },
                                  setURL: { url, _ in attempts.append(url); return url == systemDefault })

        #expect(found)
        #expect(attempts == [cached, systemDefault])
    }

    @Test("Reports nothing when no screen shows a processed wallpaper")
    func nothingToMigrate() {
        let migration = makeMigration(existing: [])
        var setCalled = false

        let found = migration.run(screens: [1], currentURL: { _ in userWallpaper },
                                  setURL: { _, _ in setCalled = true; return true })

        #expect(!found)
        #expect(!setCalled)
    }
}
