//
//  TopNotchWallpaperStoreTests.swift
//  OnlySwitchTests
//

import Foundation
import Testing
@testable import AppFeature

struct TopNotchWallpaperStoreTests {
    private let appDirectory = URL(fileURLWithPath: "/Users/test/Library/Application Support/OnlySwitch")
    private let systemDefault = TopNotchWallpaperStore.systemDefaultWallpaper

    private func makeStore(existing: Set<String>, defaults: UserDefaults? = nil) -> TopNotchWallpaperStore {
        TopNotchWallpaperStore(
            appDirectory: appDirectory,
            defaults: defaults ?? Self.freshDefaults(),
            fileExists: { existing.contains($0.path) }
        )
    }

    private static func freshDefaults() -> UserDefaults {
        let suite = "TopNotchWallpaperStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private var processedURL: URL {
        appDirectory.appendingPathComponent("processed/ABC.jpg")
    }

    private var cachedOriginalURL: URL {
        appDirectory.appendingPathComponent("original/ABC.jpg")
    }

    @Test("Recognises processed wallpapers by folder layout, not exact path")
    func recognisesProcessedWallpaper() {
        let store = makeStore(existing: [])
        #expect(store.isProcessedWallpaper(processedURL))
        #expect(store.isProcessedWallpaper(URL(fileURLWithPath: "/Users/other/Library/Application Support/OnlySwitch/processed/X.heic")))
        #expect(!store.isProcessedWallpaper(cachedOriginalURL))
        #expect(!store.isProcessedWallpaper(URL(fileURLWithPath: "/System/Library/Desktop Pictures/Sequoia.heic")))
    }

    @Test("Prefers the recorded source wallpaper, then the cached original, then the system default")
    func ordersCandidates() {
        let source = URL(fileURLWithPath: "/Users/test/Pictures/beach.heic")
        let store = makeStore(existing: [source.path, cachedOriginalURL.path, systemDefault.path])
        store.recordSource(source, forProcessedName: "ABC.jpg")

        #expect(store.restoreCandidates(for: processedURL) == [source, cachedOriginalURL, systemDefault])
    }

    @Test("Skips the cached original when the cache folder was deleted (reinstall/cleanup)")
    func fallsBackWhenCacheMissing() {
        let source = URL(fileURLWithPath: "/Users/test/Pictures/beach.heic")
        let store = makeStore(existing: [source.path, systemDefault.path])
        store.recordSource(source, forProcessedName: "ABC.jpg")

        #expect(store.restoreCandidates(for: processedURL) == [source, systemDefault])
    }

    @Test("Falls back to the system default when nothing was recorded or cached")
    func fallsBackToSystemDefault() {
        let store = makeStore(existing: [systemDefault.path])
        #expect(store.restoreCandidates(for: processedURL) == [systemDefault])
    }

    @Test("Ignores a recorded source that no longer exists")
    func ignoresMissingSource() {
        let source = URL(fileURLWithPath: "/Users/test/Pictures/deleted.jpg")
        let store = makeStore(existing: [cachedOriginalURL.path, systemDefault.path])
        store.recordSource(source, forProcessedName: "ABC.jpg")

        #expect(store.restoreCandidates(for: processedURL) == [cachedOriginalURL, systemDefault])
    }

    @Test("Never records an OnlySwitch-generated wallpaper as the source")
    func doesNotRecordProcessedAsSource() {
        let store = makeStore(existing: [processedURL.path, systemDefault.path])
        store.recordSource(appDirectory.appendingPathComponent("processed/OLD.jpg"), forProcessedName: "ABC.jpg")

        #expect(store.recordedSource(forProcessedName: "ABC.jpg") == nil)
    }

    @Test("Recorded sources persist across store instances")
    func persistsSources() {
        let defaults = Self.freshDefaults()
        let source = URL(fileURLWithPath: "/Users/test/Pictures/beach.heic")
        makeStore(existing: [], defaults: defaults).recordSource(source, forProcessedName: "ABC.jpg")

        #expect(makeStore(existing: [], defaults: defaults).recordedSource(forProcessedName: "ABC.jpg") == source)
    }

    @Test("Returns no candidates for a wallpaper OnlySwitch did not generate")
    func noCandidatesForForeignWallpaper() {
        let store = makeStore(existing: [systemDefault.path])
        #expect(store.restoreCandidates(for: URL(fileURLWithPath: "/Users/test/Pictures/beach.heic")).isEmpty)
    }
}
