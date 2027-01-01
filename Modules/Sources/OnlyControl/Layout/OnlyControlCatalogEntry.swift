import Foundation

/// A module that can currently be shown. Built fresh from live state; never persisted.
public struct OnlyControlCatalogEntry: Equatable, Identifiable, Sendable {
    public var id: String { kind.persistentID }
    public let kind: OnlyControlModuleKind
    /// Already localized display title.
    public let title: String
    public let symbolName: String?
    /// PNG for controls whose icon is not an SF Symbol (switch images, Shortcut artwork).
    public let iconData: Data?
    /// Key in the legacy `onlyControlOrderWeight` dictionary, for migration.
    public let legacyOrderKey: String?
    public let defaultWeight: Int
    /// Whether the gallery lists it. `false` for a module that only stays because it is placed.
    public let isOffered: Bool

    public init(kind: OnlyControlModuleKind, title: String, symbolName: String?, iconData: Data?,
                legacyOrderKey: String?, defaultWeight: Int, isOffered: Bool = true) {
        self.kind = kind; self.title = title; self.symbolName = symbolName; self.iconData = iconData
        self.legacyOrderKey = legacyOrderKey; self.defaultWeight = defaultWeight
        self.isOffered = isOffered
    }
}

public struct OnlyControlResolvedModule: Equatable, Identifiable, Sendable {
    public let id: String
    public let kind: OnlyControlModuleKind
    public let size: OnlyControlModuleSize
    public let entry: OnlyControlCatalogEntry

    public init(id: String, kind: OnlyControlModuleKind, size: OnlyControlModuleSize, entry: OnlyControlCatalogEntry) {
        self.id = id; self.kind = kind; self.size = size; self.entry = entry
    }
}
