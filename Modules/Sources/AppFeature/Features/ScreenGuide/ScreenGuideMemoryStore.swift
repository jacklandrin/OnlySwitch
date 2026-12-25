import AppKit
import Dependencies
import Extensions
import Foundation
import ScreenGuide

/// One Markdown file per memory. The user may edit them, so nothing in them is trusted to be well formed.
actor ScreenGuideMemoryStore {
    private static let sizeLimit = 16 * 1024
    private static let ending = "md"

    private let directory: URL
    private let trash: @Sendable (URL) throws -> Void
    private var files: FileManager { .default }

    init(directory: URL, trash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.directory = directory; self.trash = trash
    }

    /// The newest first.
    func load() -> [ScreenGuideMemory] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let found = (try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return found.filter { $0.pathExtension.lowercased() == Self.ending }.compactMap { url -> (memory: ScreenGuideMemory, date: Date)? in
            // Not a link, which could lead to any other file.
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true, values.fileSize ?? .max <= Self.sizeLimit,
                  let text = try? String(contentsOf: url, encoding: .utf8),
                  let memory = ScreenGuideMemory(id: url.lastPathComponent, file: text) else { return nil }
            return (memory, values.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.date == $1.date ? $0.memory.id < $1.memory.id : $0.date > $1.date }
        .prefix(ScreenGuideMemory.maximumCount).map(\.memory)
    }

    func save(_ memory: ScreenGuideMemory) -> Bool {
        guard prepare(), let url = memory.id.isEmpty ? newFile(for: memory.text) : file(memory.id) else { return false }
        do {
            try Data(memory.file.utf8).write(to: url, options: .atomic)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    func delete(_ id: String) -> Bool {
        guard let url = file(id) else { return false }
        return (try? trash(url)) != nil
    }

    /// For the Finder. Nil when it could not be made.
    func folder() -> URL? { prepare() ? directory : nil }

    private func prepare() -> Bool {
        var isDirectory: ObjCBool = false
        if files.fileExists(atPath: directory.path, isDirectory: &isDirectory) { return isDirectory.boolValue }
        return (try? files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil
    }

    /// Nothing outside the folder, and only what `load` would read.
    private func file(_ id: String) -> URL? {
        let url = directory.appendingPathComponent(id, isDirectory: false)
        guard !id.isEmpty, !id.hasPrefix("."), !id.contains("/"), url.pathExtension.lowercased() == Self.ending,
              (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { return nil }
        return url
    }

    /// Named after how the text begins.
    private func newFile(for text: String) -> URL? {
        let words = text.prefix(40).split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
        let name = words.isEmpty ? "memory" : String(words.prefix(30))
        return (1...ScreenGuideMemory.maximumCount * 2).lazy
            .map { self.directory.appendingPathComponent($0 == 1 ? "\(name).\(Self.ending)" : "\(name)-\($0).\(Self.ending)") }
            .first { !self.files.fileExists(atPath: $0.path) }
    }
}

extension ScreenGuideMemoryClient {
    static let app = live(
        ScreenGuideMemoryStore(directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".onlyswitch/memories")),
        defaults: .standard
    )

    static func live(_ store: ScreenGuideMemoryStore, defaults: UserDefaults) -> Self {
        // `UserDefaults` is documented as thread-safe but not declared `Sendable`.
        let defaults = UncheckedSendable(defaults)
        let key = UserDefaults.Key.screenGuideMemory
        return Self(
            isOn: { defaults.value.object(forKey: key) as? Bool ?? true },
            setIsOn: { defaults.value.set($0, forKey: key) },
            load: { await store.load() }, save: { await store.save($0) }, delete: { await store.delete($0) },
            showFolder: {
                guard let folder = await store.folder() else { return }
                _ = await MainActor.run { NSWorkspace.shared.open(folder) }
            }
        )
    }
}
