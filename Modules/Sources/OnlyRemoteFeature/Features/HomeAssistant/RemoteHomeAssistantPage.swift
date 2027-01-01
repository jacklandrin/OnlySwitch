import Foundation
import RemoteCore

struct RemoteHomeAssistantGroup: Equatable, Identifiable, Sendable {
    /// The device. `nil` for entities without one; they have no header.
    let title: String?
    let entities: [RemoteHomeAssistantEntity]
    var id: String? { title }
}

struct RemoteHomeAssistantSection: Equatable, Identifiable, Sendable {
    typealias ID = String?

    /// The area. `nil` for entities without one; the view says "Other Devices".
    let title: String?
    let isCollapsed: Bool
    let groups: [RemoteHomeAssistantGroup]
    var id: ID { title }
}

/// What the tab shows.
enum RemoteHomeAssistantPage: Equatable, Sendable {
    enum Notice: CaseIterable, Equatable, Sendable { case connecting, offline, needsAttention }

    case noMac
    case macOffline
    case needsUpgrade
    /// Waiting for the first snapshot of the ticked devices.
    case loading
    case notConfigured
    /// Connected, but nothing is ticked in the settings of the Mac.
    case noneSelected
    /// The search finds nothing.
    case noMatches
    /// No connection to Home Assistant, and no device is known.
    case unavailable(Notice)
    /// With a notice these are the last known values.
    case list([RemoteHomeAssistantSection], notice: Notice?)
}

extension RemoteHomeAssistantFeature.State {
    var page: RemoteHomeAssistantPage {
        guard selectedMacID != nil else { return .noMac }
        guard connectionState == .authenticated else { return .macOffline }
        if isUpgradeRequired { return .needsUpgrade }
        guard let snapshot, snapshotScope?.includesSelected == true else { return .loading }
        let notice: RemoteHomeAssistantPage.Notice?
        switch snapshot.status {
        case .notConfigured: return .notConfigured
        case .connected: notice = nil
        case .connecting: notice = .connecting
        case .offline: notice = .offline
        case .needsAttention: notice = .needsAttention
        }
        let ticked = offeredEntities
        guard ticked.isEmpty == false else { return notice.map { .unavailable($0) } ?? .noneSelected }

        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = query.isEmpty ? ticked : ticked.filter { entity in
            [entity.name, entity.device, entity.section].contains {
                $0?.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
        guard found.isEmpty == false else { return .noMatches }
        let sections = found.grouped(by: \.section).map { area, entities in
            RemoteHomeAssistantSection(
                title: area,
                // A search shows everything it finds.
                isCollapsed: query.isEmpty && collapsedSections.contains(area),
                groups: entities.grouped(by: \.device).map { .init(title: $0, entities: $1) }
            )
        }
        return .list(sections, notice: notice)
    }

    /// The ticked entities, for the gallery. Empty until a snapshot has all of them.
    var offeredEntities: [RemoteHomeAssistantEntity] {
        guard let snapshot, snapshotScope?.includesSelected == true, snapshot.status != .notConfigured else { return [] }
        return snapshot.entities.filter(\.isSelected)
    }

    /// Why the gallery offers nothing. `nil` while it offers something or is loading.
    var galleryNoticeKey: String? {
        guard selectedMacID != nil, offeredEntities.isEmpty else { return nil }
        guard connectionState == .authenticated else { return "The selected Mac is offline." }
        if isUpgradeRequired { return RemoteHomeAssistantStrings.key(for: .needsUpgrade) }
        guard let snapshot, snapshotScope?.includesSelected == true else { return nil }
        return switch snapshot.status {
        case .notConfigured: RemoteHomeAssistantStrings.key(for: .notConfigured)
        case .connected: "Choose the devices to show here in the Home Assistant settings of OnlySwitch on your Mac."
        case .connecting: RemoteHomeAssistantStrings.key(for: .connecting)
        case .offline: RemoteHomeAssistantStrings.key(for: .offline)
        case .needsAttention: RemoteHomeAssistantStrings.key(for: .needsAttention)
        }
    }
}

private extension [RemoteHomeAssistantEntity] {
    /// Groups in the order of their first entity, each keeping the order of the Mac.
    func grouped(by title: (RemoteHomeAssistantEntity) -> String?) -> [(String?, [RemoteHomeAssistantEntity])] {
        var order: [String?] = []
        var groups: [String?: [RemoteHomeAssistantEntity]] = [:]
        for entity in self {
            let key = title(entity)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(entity)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }
}
