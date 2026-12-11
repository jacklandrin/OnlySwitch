import Foundation
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeLayoutPersistenceTests {
    private let firstMac = UUID(uuidString: "00000000-0000-0000-0000-000000000311")!
    private let secondMac = UUID(uuidString: "00000000-0000-0000-0000-000000000312")!

    private func layout(_ macID: UUID, _ id: String, version: Int = MacCustomizeLayout.currentVersion) -> MacCustomizeLayout {
        MacCustomizeLayout(macID: macID, version: version, entries: [.init(id: id, size: .wide, title: "Title")])
    }

    @Test func inMemoryLayoutsArePerMacAndForgettingRemovesOnlyThatMac() async throws {
        let persistence = RemotePersistenceClient.inMemory()
        #expect(try await persistence.loadCustomizeLayout(firstMac) == nil)
        try await persistence.saveCustomizeLayout(layout(firstMac, "mixer.system"))
        try await persistence.saveCustomizeLayout(layout(secondMac, "brightness.1"))
        #expect(try await persistence.loadCustomizeLayout(firstMac) == layout(firstMac, "mixer.system"))
        #expect(try await persistence.loadCustomizeLayout(secondMac) == layout(secondMac, "brightness.1"))

        try await persistence.forgetMac(firstMac)

        #expect(try await persistence.loadCustomizeLayout(firstMac) == nil)
        #expect(try await persistence.loadCustomizeLayout(secondMac) == layout(secondMac, "brightness.1"))
    }

    @Test func inMemoryIgnoresLateSavesForTombstonedMacs() async throws {
        let persistence = RemotePersistenceClient.inMemory()
        try await persistence.markMacTombstoned(firstMac)
        try await persistence.saveCustomizeLayout(layout(firstMac, "mixer.system"))
        #expect(try await persistence.loadCustomizeLayout(firstMac) == nil)
    }

    @Test func inMemoryKeepsUnknownEntriesAndNewerVersionsVerbatim() async throws {
        let persistence = RemotePersistenceClient.inMemory()
        let future = layout(firstMac, "widget.clock", version: MacCustomizeLayout.currentVersion + 1)
        try await persistence.saveCustomizeLayout(future)
        #expect(try await persistence.loadCustomizeLayout(firstMac) == future)
    }

    @Test func fileBackedLayoutRoundTripsAndCorruptDataThrowsInsteadOfLookingMissing() async throws {
        let suite = "RemoteCustomizeLayoutPersistenceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RemoteFilePersistenceStore(defaultsSuiteName: suite, rootURL: root)
        let client = RemotePersistenceClient.fileBacked(store: store, keychain: .inMemory())

        #expect(try await client.loadCustomizeLayout(firstMac) == nil)
        try await client.saveCustomizeLayout(layout(firstMac, "mixer.system"))
        #expect(try await client.loadCustomizeLayout(firstMac) == layout(firstMac, "mixer.system"))
        #expect(try await client.loadCustomizeLayout(secondMac) == nil)

        // Persistence contract: file name and per-Mac folder must never change.
        let file = root
            .appendingPathComponent(firstMac.uuidString.lowercased(), isDirectory: true)
            .appendingPathComponent("customize-layout.json")
        #expect(FileManager.default.fileExists(atPath: file.path))
        try Data("not json".utf8).write(to: file)
        await #expect(throws: (any Error).self) { try await client.loadCustomizeLayout(firstMac) }
        // A failed load never rewrites the file.
        #expect(try Data(contentsOf: file) == Data("not json".utf8))
    }

    @Test func fileBackedLayoutPreservesNewerVersionsAndUnknownEntries() async throws {
        let suite = "RemoteCustomizeLayoutPersistenceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RemoteFilePersistenceStore(defaultsSuiteName: suite, rootURL: root)
        let client = RemotePersistenceClient.fileBacked(store: store, keychain: .inMemory())

        let future = layout(firstMac, "widget.clock", version: MacCustomizeLayout.currentVersion + 1)
        try await client.saveCustomizeLayout(future)
        #expect(try await client.loadCustomizeLayout(firstMac) == future)
    }

    @Test func reviewDemoKeepsLayoutsUntilReset() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let persistence = RemotePersistenceClient.reviewDemo(runtime: runtime)
        let mac = RemoteReviewDemoRuntime.studioMacID
        #expect(try await persistence.loadCustomizeLayout(mac) == nil)
        try await persistence.saveCustomizeLayout(layout(mac, "mixer.system"))
        #expect(try await persistence.loadCustomizeLayout(mac) == layout(mac, "mixer.system"))
        await runtime.reset()
        #expect(try await persistence.loadCustomizeLayout(mac) == nil)
    }

    @Test func reviewDemoForgettingAMacDropsItsLayout() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let persistence = RemotePersistenceClient.reviewDemo(runtime: runtime)
        let mac = RemoteReviewDemoRuntime.studioMacID
        try await persistence.saveCustomizeLayout(layout(mac, "mixer.system"))
        try await persistence.forgetMac(mac)
        #expect(try await persistence.loadCustomizeLayout(mac) == nil)
    }
}
