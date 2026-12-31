import Foundation
import MenuBarSpacing
import Testing
@testable import AppFeature

/// Everything is in memory or in a throwaway suite; the real status item preferences are never touched.
struct MenuBarSpacingPreferenceStoreTests {
    private static let spacingKey = "NSStatusItemSpacing"
    private static let paddingKey = "NSStatusItemSelectionPadding"

    private enum Event: Equatable { case read(String), write(String, Int?), synchronize }

    private struct Preferences {
        var values: [String: Int] = [:]
        var events: [Event] = []
        var losesWrites = false
        var now: TimeInterval = 100

        var writes: [Event] { events.filter { if case .write = $0 { true } else { false } } }
    }

    private let preferences = TestMutex(Preferences())

    private func withDefaults(_ body: (UserDefaults) async throws -> Void) async throws {
        let suite = "MenuBarSpacingPreferenceStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await body(defaults)
    }

    private func makeStore(_ defaults: UserDefaults, ownLaunch: TimeInterval = 50) -> MenuBarSpacingPreferenceStore {
        let preferences = preferences
        return MenuBarSpacingPreferenceStore(
            read: { key in
                preferences.withLock {
                    $0.events.append(.read(key))
                    return $0.values[key]
                }
            },
            write: { key, value in
                preferences.withLock {
                    $0.events.append(.write(key, value))
                    if $0.losesWrites == false { $0.values[key] = value }
                }
            },
            synchronize: {
                preferences.withLock { $0.events.append(.synchronize) }
                return true
            },
            defaults: defaults,
            now: { Date(timeIntervalSince1970: preferences.withLock { $0.now }) },
            ownLaunchDate: Date(timeIntervalSince1970: ownLaunch)
        )
    }

    @Test func missingKeysMeanTheDefaultAndLoadingWritesNothing() async throws {
        try await withDefaults { defaults in
            let value = await makeStore(defaults).load()
            #expect(value == .init(spacing: 16, ownAppIsPending: false))
            #expect(preferences.withLock { $0.writes }.isEmpty)
        }
    }

    @Test(arguments: [(0, 0), (8, 8), (15, 15), (20, 16), (24, 16)])
    func savingWritesSpacingAndLimitedPadding(spacing: Int, padding: Int) async throws {
        try await withDefaults { defaults in
            let value = try await makeStore(defaults).save(spacing)
            #expect(value.spacing == spacing)
            #expect(preferences.withLock { $0.values } == [Self.spacingKey: spacing, Self.paddingKey: padding])
        }
    }

    @Test func savingTheDefaultRemovesBothKeys() async throws {
        preferences.withLock { $0.values = [Self.spacingKey: 4, Self.paddingKey: 4] }
        try await withDefaults { defaults in
            let value = try await makeStore(defaults).save(16)
            #expect(value.spacing == 16)
            #expect(preferences.withLock { $0.values }.isEmpty)
            let writes = preferences.withLock { $0.writes }
            #expect(writes.contains(.write(Self.spacingKey, nil)))
            #expect(writes.contains(.write(Self.paddingKey, nil)))
        }
    }

    @Test func savingSynchronizesAfterWritingAndThenReadsBack() async throws {
        try await withDefaults { defaults in
            _ = try await makeStore(defaults).save(8)
            let events = preferences.withLock { $0.events }
            let lastWrite = try #require(events.lastIndex { if case .write = $0 { true } else { false } })
            let synchronize = try #require(events.lastIndex(of: .synchronize))
            let readBack = try #require(events.lastIndex(of: .read(Self.spacingKey)))
            #expect(lastWrite < synchronize)
            #expect(synchronize < readBack)
        }
    }

    @Test(arguments: [8, 16])
    func readBackMismatchIsAnErrorAndLeavesNoHistory(spacing: Int) async throws {
        preferences.withLock { $0.values = [Self.spacingKey: 4, Self.paddingKey: 4] }
        try await withDefaults { defaults in
            // Launched after the failed save, so a wrongly recorded change would make it pending.
            let store = makeStore(defaults, ownLaunch: 250)
            _ = await store.load()
            preferences.withLock { $0.losesWrites = true; $0.now = 200 }
            await #expect(throws: (any Error).self) { _ = try await store.save(spacing) }
            preferences.withLock { $0.now = 300 }
            #expect(await store.load() == .init(spacing: 4, ownAppIsPending: false))
        }
    }

    @Test(arguments: [(150.0, true), (250.0, false)])
    func savedChangeMakesOnlyOlderLaunchesPending(ownLaunch: TimeInterval, isPending: Bool) async throws {
        try await withDefaults { defaults in
            let first = makeStore(defaults, ownLaunch: ownLaunch)
            _ = await first.load()
            preferences.withLock { $0.now = 200 }
            let saved = try await first.save(8)
            #expect(saved == .init(spacing: 8, ownAppIsPending: isPending))
            #expect(defaults.object(forKey: "menuBarSpacingHistory") != nil)

            // The history survives a relaunch.
            preferences.withLock { $0.now = 300 }
            #expect(await makeStore(defaults, ownLaunch: ownLaunch).load()
                == .init(spacing: 8, ownAppIsPending: isPending))
        }
    }

    @Test func returningToTheOldValueClearsPending() async throws {
        try await withDefaults { defaults in
            let store = makeStore(defaults, ownLaunch: 150)
            _ = await store.load()
            preferences.withLock { $0.now = 200 }
            let changed = try await store.save(8)
            #expect(changed.ownAppIsPending)
            preferences.withLock { $0.now = 300 }
            let restored = try await store.save(16)
            #expect(restored.ownAppIsPending == false)
        }
    }

    @Test(arguments: [(150.0, true), (250.0, false)])
    func externalChangeIsDatedWhenNoticed(ownLaunch: TimeInterval, isPending: Bool) async throws {
        try await withDefaults { defaults in
            let store = makeStore(defaults, ownLaunch: ownLaunch)
            _ = await store.load()
            preferences.withLock { $0.values = [Self.spacingKey: 6]; $0.now = 200 }
            #expect(await store.load() == .init(spacing: 6, ownAppIsPending: isPending))
            #expect(preferences.withLock { $0.writes }.isEmpty)
        }
    }

    @Test func externalValueOutsideTheRangeIsNotRewritten() async throws {
        preferences.withLock { $0.values = [Self.spacingKey: 40] }
        try await withDefaults { defaults in
            let value = await makeStore(defaults).load()
            #expect(MenuBarSpacingLimits.clamped(Double(value.spacing)) == 24)
            #expect(preferences.withLock { $0.writes }.isEmpty)
            #expect(preferences.withLock { $0.values } == [Self.spacingKey: 40])
        }
    }
}

struct MenuBarSpacingStoredValueTests {
    @Test func stringsAndNumbersAreRead() {
        #expect(MenuBarSpacingPreferenceStore.number("8") == 8)
        #expect(MenuBarSpacingPreferenceStore.number(" 6 ") == 6)
        #expect(MenuBarSpacingPreferenceStore.number(NSNumber(value: 12)) == 12)
        #expect(MenuBarSpacingPreferenceStore.number("wide") == nil)
        #expect(MenuBarSpacingPreferenceStore.number(nil) == nil)
    }

    private func store(_ current: TestMutex<[String: Int]>, anyHost: [String: Int], defaults: UserDefaults) -> MenuBarSpacingPreferenceStore {
        MenuBarSpacingPreferenceStore(
            read: { key in current.withLock { $0[key] } },
            readAnyHost: { anyHost[$0] },
            write: { key, value in current.withLock { $0[key] = value } },
            synchronize: { true },
            defaults: defaults, now: { .now }, ownLaunchDate: nil
        )
    }

    @Test func anyHostValueIsShownAndAResetOverridesIt() async throws {
        let suite = "MenuBarSpacingAnyHost.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let current = TestMutex<[String: Int]>([:])
        let store = store(current, anyHost: ["NSStatusItemSpacing": 6], defaults: defaults)
        #expect(await store.load().spacing == 6)
        #expect(await store.hasStoredOverride() == false)
        _ = try await store.save(16)
        #expect(current.withLock { $0 } == ["NSStatusItemSpacing": 16])
        #expect(await store.load().spacing == 16)
        #expect(await store.hasStoredOverride())
    }

    @Test func eitherKeyCountsAsAnOverride() async throws {
        let suite = "MenuBarSpacingOverride.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let current = TestMutex<[String: Int]>(["NSStatusItemSelectionPadding": 4])
        #expect(await store(current, anyHost: [:], defaults: defaults).hasStoredOverride())
    }
}
