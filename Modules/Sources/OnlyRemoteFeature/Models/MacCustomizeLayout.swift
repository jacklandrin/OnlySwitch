import Foundation

/// The Customize page arrangement for one Mac, stored as `customize-layout.json` in that Mac's folder.
/// Decoding is forward compatible: unknown sizes fall back, unknown module ids are kept.
struct MacCustomizeLayout: Codable, Equatable, Sendable {
    static let currentVersion = 1

    struct Entry: Codable, Equatable, Sendable {
        /// `RemoteCustomizeModuleKind.persistentID`. Ids this build does not know are kept for newer builds.
        var id: String
        var size: RemoteCustomizeModuleSize
        /// The name last seen for the module, shown while its source is unavailable.
        var title: String?

        init(id: String, size: RemoteCustomizeModuleSize, title: String? = nil) {
            self.id = id
            self.size = size
            self.title = title
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            size = (try? container.decode(RemoteCustomizeModuleSize.self, forKey: .size)) ?? .small
            title = try container.decodeIfPresent(String.self, forKey: .title)
        }
    }

    let macID: UUID
    var version: Int
    var entries: [Entry]

    init(macID: UUID, version: Int = Self.currentVersion, entries: [Entry] = []) {
        self.macID = macID
        self.version = version
        self.entries = entries
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        macID = try container.decode(UUID.self, forKey: .macID)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        entries = try container.decode([Entry].self, forKey: .entries)
    }
}
