import AppKit
import ComposableArchitecture
import Defines
import Extensions
import Foundation
import HomeAssistant
import Testing
@testable import AppFeature

/// An in-memory Keychain service. Nothing here reaches the real one.
private final class MemoryBackend: Sendable {
    enum Event: Equatable, Sendable { case wrote(String), deleted(String) }
    struct Failure: Error {}

    let items: LockIsolated<[String: Data]>
    let log = LockIsolated<[Event]>([])
    let failsWriting = LockIsolated(false)
    let failsListing = LockIsolated(false)
    let undeletable = LockIsolated<Set<String>>([])

    init(_ tokens: [String: String] = [:]) {
        items = LockIsolated(tokens.mapValues { Data($0.utf8) })
    }

    var origins: Set<String> { Set(items.value.keys) }

    var store: HomeAssistantCredentialStore {
        HomeAssistantCredentialStore(backend: HomeAssistantCredentialBackend(
            accounts: { [self] in
                if failsListing.value { throw Failure() }
                return items.value.keys.sorted()
            },
            load: { [self] in items.value[$0] },
            upsert: { [self] data, account in
                if failsWriting.value { throw Failure() }
                items.withValue { $0[account] = data }
                log.withValue { $0.append(.wrote(account)) }
            },
            delete: { [self] account in
                if undeletable.value.contains(account) { throw Failure() }
                items.withValue { $0[account] = nil }
                log.withValue { $0.append(.deleted(account)) }
            }
        ))
    }
}

struct HomeAssistantCredentialTests {
    private let old = "http://old.local", new = "https://new.example"

    @Test func aTokenIsReturnedOnlyForItsExactOrigin() async throws {
        let client = MemoryBackend().store.client
        try await client.save("token", "http://ha.local")
        #expect(try await client.token("http://ha.local") == "token")
        for origin in ["https://ha.local", "http://ha.local:8123", "http://ha.local/", "http://ha", "http://ha.local.evil.example", ""] {
            #expect(try await client.token(origin) == nil, "\(origin)")
        }
    }

    @Test func aTokenCanBeReplaced() async throws {
        let backend = MemoryBackend([old: "first"])
        let store = backend.store
        try await store.save("second", for: old)
        #expect(try await store.token(for: old) == "second")
        #expect(backend.log.value == [.wrote(old)], "The item is never missing in between")
    }

    @Test func aNewOriginReplacesAllOthersAfterItWasWritten() async throws {
        let backend = MemoryBackend([old: "old"])
        try await backend.store.save("new", for: new)
        #expect(backend.log.value == [.wrote(new), .deleted(old)])
        #expect(backend.origins == [new])
    }

    @Test(arguments: [true, false])
    func aFailedWriteChangesNothing(sameOrigin: Bool) async throws {
        let backend = MemoryBackend([old: "old"])
        backend.failsWriting.setValue(true)
        let store = backend.store
        await #expect(throws: (any Error).self) { try await store.save("new", for: sameOrigin ? old : new) }
        #expect(try await store.token(for: old) == "old")
        #expect(backend.origins == [old])
    }

    /// The new token is stored, so reporting a failure would be wrong. The rest goes with the next save.
    @Test(arguments: [true, false])
    func aFailedCleanupDoesNotFailTheSave(listingFails: Bool) async throws {
        let backend = MemoryBackend([old: "old"])
        backend.failsListing.setValue(listingFails)
        backend.undeletable.setValue(listingFails ? [] : [old])
        let store = backend.store
        try await store.save("new", for: new)
        #expect(try await store.token(for: new) == "new")
        #expect(backend.origins == [old, new])

        backend.failsListing.setValue(false)
        backend.undeletable.setValue([])
        try await store.save("newer", for: new)
        #expect(backend.origins == [new])
    }

    @Test func deletingRemovesEveryToken() async throws {
        let backend = MemoryBackend([old: "old", new: "new"])
        try await backend.store.client.deleteAll()
        #expect(backend.origins.isEmpty)
    }

    @Test func deletingReportsWhatIsLeftAndRemovesTheRest() async throws {
        let backend = MemoryBackend(["a": "1", "b": "2", "c": "3"])
        backend.undeletable.setValue(["a"])
        await #expect(throws: (any Error).self) { try await backend.store.deleteAll() }
        #expect(backend.origins == ["a"])
    }
}

/// The preferences, and the whole way of a server from the settings page to the stores.
@MainActor
struct HomeAssistantCredentialStorageTests {
    private static let token = "eyJ-secret-token"
    private let old = "http://old.local", new = "https://new.example"

    private func withDefaults(_ body: @MainActor (UserDefaults, _ suite: String) async throws -> Void) async throws {
        let suite = "HomeAssistantCredentialTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await body(defaults, suite)
    }

    private func settings(_ defaults: UserDefaults) -> HomeAssistantSettingsClient {
        .app(defaults: defaults, notificationCenter: NotificationCenter())
    }

    /// Enters the new server and waits for the result.
    private func connect(_ defaults: UserDefaults, _ backend: MemoryBackend) async throws {
        let credentials = backend.store.client, settings = settings(defaults)
        let state = HomeAssistantSettingsFeature.State(server: try .parse(old))
        let store = TestStore(initialState: state) {
            HomeAssistantSettingsFeature()
        } withDependencies: {
            $0.homeAssistantClient.verify = { _, _ in }
            $0.homeAssistantCredentialClient = credentials
            $0.homeAssistantSettingsClient = settings
        }
        store.exhaustivity = .off
        await store.send(.addressChanged(new))
        await store.send(.tokenChanged(Self.token))
        await store.send(.connectTapped)
        await store.receive(\.connectFinished)
    }

    @Test func preferencesAreStoredUnderTheirKeys() async throws {
        try await withDefaults { defaults, _ in
            let client = settings(defaults)
            #expect(client.serverOrigin() == nil)
            #expect(!client.showsHidden())
            client.setServerOrigin(old)
            client.setShowsHidden(true)
            #expect(defaults.string(forKey: UserDefaults.Key.homeAssistantServerURL) == old)
            #expect(defaults.object(forKey: UserDefaults.Key.homeAssistantShowsHidden) as? Bool == true)
            #expect(client.serverOrigin() == old)
            #expect(client.showsHidden())
            client.setServerOrigin(nil)
            #expect(defaults.object(forKey: UserDefaults.Key.homeAssistantServerURL) == nil)
        }
    }

    @Test func theSelectionIsStoredAsASortedList() async throws {
        try await withDefaults { defaults, _ in
            let key = UserDefaults.Key.homeAssistantSelectedEntities
            let client = settings(defaults)
            #expect(client.selectedEntities().isEmpty)
            let ids = Set(["switch.pump", "light.desk", "scene.movie"].compactMap { HomeAssistantEntityID($0) })
            client.setSelectedEntities(ids)
            #expect(defaults.stringArray(forKey: key) == ["light.desk", "scene.movie", "switch.pump"])
            #expect(client.selectedEntities() == ids)
            client.setSelectedEntities([])
            #expect(defaults.object(forKey: key) == nil)
            #expect(client.selectedEntities().isEmpty)
        }
    }

    /// A backup can be edited by hand.
    @Test func invalidStoredEntitiesAreIgnored() async throws {
        try await withDefaults { defaults, _ in
            let key = UserDefaults.Key.homeAssistantSelectedEntities
            let client = settings(defaults)
            defaults.set(["light.desk", "", "no_domain", "Light.Desk", "light.desk", "a.b.c"], forKey: key)
            #expect(client.selectedEntities().map(\.rawValue) == ["light.desk"])
            defaults.set(5, forKey: key)
            #expect(client.selectedEntities().isEmpty)
        }
    }

    /// The tab depends on the server, and Settings → Tabs listens to this notification.
    @Test func onlyAChangedOriginIsAnnounced() async throws {
        try await withDefaults { defaults, _ in
            let center = NotificationCenter()
            let count = TestMutex(0)
            let observer = center.addObserver(forName: .changeSettings, object: nil, queue: nil) { _ in
                count.withLock { $0 += 1 }
            }
            defer { center.removeObserver(observer) }
            let client = HomeAssistantSettingsClient.app(defaults: defaults, notificationCenter: center)
            client.setShowsHidden(true)
            client.setSelectedEntities(Set([HomeAssistantEntityID("light.desk")].compactMap(\.self)))
            #expect(count.withLock { $0 } == 0)
            client.setServerOrigin(old)
            client.setServerOrigin(old)
            #expect(count.withLock { $0 } == 1)
            client.setServerOrigin(nil)
            #expect(count.withLock { $0 } == 2)
        }
    }

    @Test func aSavedServerLeavesItsTokenOnlyInTheKeychain() async throws {
        try await withDefaults { defaults, suite in
            defaults.set(old, forKey: UserDefaults.Key.homeAssistantServerURL)
            let backend = MemoryBackend([old: "old"])
            try await connect(defaults, backend)

            #expect(defaults.string(forKey: UserDefaults.Key.homeAssistantServerURL) == new)
            #expect(backend.items.value == [new: Data(Self.token.utf8)])
            let everything = String(describing: defaults.persistentDomain(forName: suite) ?? [:])
            #expect(everything.contains(new))
            #expect(!everything.contains(Self.token))

            let backup = SettingsBackup(
                preferences: SettingsBackup.collectPreferences(from: defaults), sharedPreferences: [:],
                radioStations: [], evolution: .init(preExecution: nil, commands: [])
            )
            let file = String(decoding: try backup.encoded(), as: UTF8.self)
            #expect(file.contains(new))
            #expect(!file.contains(Self.token))
        }
    }

    @Test func aFailedKeychainKeepsTheServerBeforeWorking() async throws {
        try await withDefaults { defaults, _ in
            defaults.set(old, forKey: UserDefaults.Key.homeAssistantServerURL)
            let backend = MemoryBackend([old: "old"])
            backend.failsWriting.setValue(true)
            try await connect(defaults, backend)

            let origin = try #require(settings(defaults).serverOrigin())
            #expect(origin == old)
            #expect(try await backend.store.token(for: origin) == "old")
        }
    }

    /// An imported address finds no token, so nothing is sent to it. The one entered here is not lost.
    @Test func anImportedAddressFindsNoToken() async throws {
        try await withDefaults { defaults, _ in
            let client = settings(defaults), credentials = MemoryBackend([old: "old"]).store.client
            client.setServerOrigin(old)
            SettingsBackup.replace(
                [UserDefaults.Key.homeAssistantServerURL: "http://imported.local"],
                in: defaults, isAllowed: SettingsBackup.isExportablePreference
            )
            let imported = try #require(client.serverOrigin())
            #expect(imported == "http://imported.local")
            #expect(try await credentials.token(imported) == nil)
            #expect(try await credentials.token(old) == "old")
        }
    }

    // MARK: - System events

    @Test func wakesAndReturningNetworksAreReported() async throws {
        let workspace = NotificationCenter()
        let (network, reachability) = AsyncStream.makeStream(of: Bool.self)
        let client = HomeAssistantSystemEventsClient.app(workspaceCenter: workspace, isNetworkAvailable: { network })
        let received = TestMutex<[HomeAssistantSystemEventsClient.Event]>([])
        let events = client.events()
        let listener = Task {
            for await event in events { received.withLock { $0.append(event) } }
        }
        defer { listener.cancel() }

        // The first value is the current state, and a repeated one is no return.
        for isAvailable in [true, true, false, false, true] { reachability.yield(isAvailable) }
        await waitUntil { received.withLock { $0.count } >= 1 }
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        await waitUntil { received.withLock { $0.count } >= 2 }
        await drainMainActor()
        #expect(received.withLock { $0 } == [.networkAvailable, .didWake])
    }
}
