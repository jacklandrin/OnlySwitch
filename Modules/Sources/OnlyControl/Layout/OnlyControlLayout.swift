import Foundation

/// The Controls page arrangement, stored as JSON in `UserDefaults.Key.onlyControlLayout`.
public struct OnlyControlLayout: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public struct Entry: Codable, Equatable, Sendable {
        /// `OnlyControlModuleKind.persistentID`; unknown ids are preserved for newer builds.
        public var id: String
        public var size: OnlyControlModuleSize

        public init(id: String, size: OnlyControlModuleSize) { self.id = id; self.size = size }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            size = (try? container.decode(OnlyControlModuleSize.self, forKey: .size)) ?? .small
        }
    }

    public var version: Int
    public var entries: [Entry]
    /// Auto-included modules the user removed; they are not appended again.
    public var removedIDs: Set<String>

    public init(version: Int = Self.currentVersion, entries: [Entry] = [], removedIDs: Set<String> = []) {
        self.version = version; self.entries = entries; self.removedIDs = removedIDs
    }
}
