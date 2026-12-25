import Foundation
@testable import AppFeature
@testable import ScreenGuide
import Testing

/// In a folder of its own, never in the user's.
struct ScreenGuideMemoryStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("memories-\(UUID().uuidString)/inner")
    private var store: ScreenGuideMemoryStore { ScreenGuideMemoryStore(directory: folder, trash: { try FileManager.default.removeItem(at: $0) }) }
    private func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }
    private func permissions(_ url: URL) throws -> Int? { try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int }

    @Test func savesReadsChangesAndDeletes() async throws {
        #expect(await store.load().isEmpty)
        #expect(await store.save(ScreenGuideMemory(text: "查天气/用: 墨迹", isLocalOnly: true)))
        #expect(await store.save(ScreenGuideMemory(text: "查天气/用: 墨迹")))
        #expect(try names() == ["查天气-用-墨迹-2.md", "查天气-用-墨迹.md"])
        #expect(try permissions(folder) == 0o700)
        #expect(try permissions(folder.appendingPathComponent("查天气-用-墨迹.md")) == 0o600)
        var memory = try #require(await store.load().first { $0.isLocalOnly })
        #expect(memory.text == "查天气/用: 墨迹")
        memory.text = "New"
        #expect(await store.save(memory))
        let all = await store.load()
        #expect(all.count == 2 && all.contains(memory))
        #expect(await store.delete(memory.id))
        #expect(await store.load().count == 1)
    }

    @Test(arguments: ["", "../secret.md", ".hidden.md", "a/b.md", "none.md", "notes.txt"])
    func nothingElseIsTouched(id: String) async throws {
        #expect(await store.save(ScreenGuideMemory(text: "a")))
        let outside = folder.deletingLastPathComponent().appendingPathComponent("secret.md")
        try "x".write(to: outside, atomically: true, encoding: .utf8)
        try "x".write(to: folder.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        #expect(await !store.delete(id))
        if !id.isEmpty { #expect(await !store.save(ScreenGuideMemory(id: id, text: "y"))) }
        #expect(try String(contentsOf: outside, encoding: .utf8) == "x")
    }

    @Test func linksLargeFilesAndOthersAreNotRead() async throws {
        #expect(await store.save(ScreenGuideMemory(text: "good")))
        let outside = folder.deletingLastPathComponent().appendingPathComponent("secret.md")
        try "x".write(to: outside, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("link.md"), withDestinationURL: outside)
        try String(repeating: "a", count: 20000).write(to: folder.appendingPathComponent("large.md"), atomically: true, encoding: .utf8)
        try Data([0xFF, 0xFE, 0xC0]).write(to: folder.appendingPathComponent("broken.md"))
        try "x".write(to: folder.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        #expect(await store.load().map(\.text) == ["good"])
    }

    @Test func theSwitchIsOnUntilTurnedOff() throws {
        let name = "memory-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let client = ScreenGuideMemoryClient.live(store, defaults: defaults)
        #expect(client.isOn())
        client.setIsOn(false)
        #expect(!client.isOn())
    }
}
