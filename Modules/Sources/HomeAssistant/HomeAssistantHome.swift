import Foundation

public struct HomeAssistantDeviceGroup: Equatable, Sendable {
    /// `nil` for entities without a known, named device. They share one group without a header.
    public let deviceID: String?
    public let title: String?
    public let entities: [HomeAssistantEntity]
}

public struct HomeAssistantSection: Equatable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        case area(id: String)
        /// Used for all sections if no entity has an area.
        case domain(String)
        /// Entities without an area while others have one.
        case other
    }

    public let kind: Kind
    /// `nil` for `.other`, whose title is localized by the view.
    public let title: String?
    public let groups: [HomeAssistantDeviceGroup]
    public var id: Kind { kind }
}

public struct HomeAssistantHome: Equatable, Sendable {
    public var entities: [HomeAssistantEntityID: HomeAssistantEntity]
    public var devices: [String: HomeAssistantDevice]
    public var areas: [String: HomeAssistantArea]

    public init(
        entities: [HomeAssistantEntityID: HomeAssistantEntity] = [:],
        devices: [String: HomeAssistantDevice] = [:],
        areas: [String: HomeAssistantArea] = [:]
    ) {
        self.entities = entities
        self.devices = devices
        self.areas = areas
    }

    /// Sections by title with `.other` last, groups by title with the group without a device last, and
    /// entities by name and then id. A query matches names and entity ids without regard to case or
    /// diacritics, and also finds entities that are hidden by default. Without a query, `selected` entities are
    /// listed even if they are hidden by default, so that they can be unticked.
    public func sections(
        query: String, showsHidden: Bool, selected: Set<HomeAssistantEntityID> = []
    ) -> [HomeAssistantSection] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = entities.values.filter { entity in
            query.isEmpty
                ? showsHidden || !entity.isHiddenByDefault || selected.contains(entity.id)
                : Self.matches(entity.name, query) || Self.matches(entity.id.rawValue, query)
        }
        return sections(listing: shown)
    }

    /// Only the given entities, hidden or not, in the same sections, groups and order as in the complete list.
    public func sections(of selected: Set<HomeAssistantEntityID>) -> [HomeAssistantSection] {
        sections(listing: selected.compactMap { entities[$0] })
    }

    /// Whether there are areas depends on all entities, not only on the listed ones.
    private func sections(listing shown: [HomeAssistantEntity]) -> [HomeAssistantSection] {
        let hasAreas = entities.values.contains { area(of: $0) != nil }
        let byKind = Dictionary(grouping: shown) { entity -> HomeAssistantSection.Kind in
            guard hasAreas else { return .domain(entity.id.domain) }
            return area(of: entity).map { .area(id: $0) } ?? .other
        }
        return byKind
            .map { kind, entities in
                HomeAssistantSection(kind: kind, title: title(of: kind), groups: groups(of: entities))
            }
            .sorted { Self.precedes($0.title, "\($0.kind)", $1.title, "\($1.kind)") }
    }

    private func area(of entity: HomeAssistantEntity) -> String? {
        entity.areaID ?? entity.deviceID.flatMap { devices[$0]?.areaID }
    }

    private func title(of kind: HomeAssistantSection.Kind) -> String? {
        switch kind {
        case let .area(id): areas[id]?.name ?? id.homeAssistantReadable
        case let .domain(domain): domain.homeAssistantReadable
        case .other: nil
        }
    }

    private func groups(of entities: [HomeAssistantEntity]) -> [HomeAssistantDeviceGroup] {
        Dictionary(grouping: entities) { entity in
            entity.deviceID.flatMap { devices[$0]?.name == nil ? nil : $0 }
        }
        .map { deviceID, entities in
            HomeAssistantDeviceGroup(
                deviceID: deviceID,
                title: deviceID.flatMap { devices[$0]?.name },
                entities: entities.sorted { Self.precedes($0.name, $0.id.rawValue, $1.name, $1.id.rawValue) }
            )
        }
        .sorted { Self.precedes($0.title, $0.deviceID ?? "", $1.title, $1.deviceID ?? "") }
    }

    private static func matches(_ text: String, _ query: String) -> Bool {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// By title, then by id. Missing titles come last.
    private static func precedes(_ title: String?, _ id: String, _ otherTitle: String?, _ otherID: String) -> Bool {
        switch (title, otherTitle) {
        case (nil, nil): return id < otherID
        case (nil, _): return false
        case (_, nil): return true
        case let (title?, otherTitle?):
            let order = title.localizedStandardCompare(otherTitle)
            return order == .orderedSame ? id < otherID : order == .orderedAscending
        }
    }
}
