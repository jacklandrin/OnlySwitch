import Foundation
import HomeAssistant
import RemoteCore

enum RemoteHomeAssistantMapper {
    /// What a peer sees of the session.
    static func snapshot(
        of state: HomeAssistantFeature.State, for subscription: RemoteHomeAssistantSubscription
    ) -> RemoteHomeAssistantSnapshot {
        map(state, for: subscription).snapshot
    }

    /// - Returns: Also how many entities of the scope the limit of a snapshot left out.
    static func map(
        _ state: HomeAssistantFeature.State, for subscription: RemoteHomeAssistantSubscription
    ) -> (snapshot: RemoteHomeAssistantSnapshot, omitted: Int) {
        let status = status(of: state.phase)
        guard status != .notConfigured else {
            return (.init(subscriptionID: subscription.id, status: status, entities: []), 0)
        }
        let scope = subscription.scope
        let requested = Set(
            scope.entityIDs.compactMap { HomeAssistantEntityID($0) }.filter { state.home.entities[$0] != nil }
        )
        let wanted = scope.includesSelected ? state.selected.union(requested) : requested
        let rows = state.home.sections(of: wanted).flatMap { section in
            section.groups.flatMap { group in
                group.entities.map { (section: section.title, device: group.title, entity: $0) }
            }
        }
        // What the phone asked for by id is never the part that is left out.
        var room = RemoteHomeAssistantLimits.entities - requested.count
        let kept = rows.filter { row in
            if requested.contains(row.entity.id) { return true }
            room -= 1
            return room >= 0
        }
        let entities = kept.map { remoteEntity($0.entity, section: $0.section, device: $0.device, in: state) }
        return (
            .init(subscriptionID: subscription.id, status: status, entities: entities),
            rows.count - kept.count
        )
    }

    private static func status(of phase: HomeAssistantPhase) -> RemoteHomeAssistantSnapshot.Status {
        switch phase {
        case .notConfigured: .notConfigured
        case .idle, .connecting, .authenticating, .loading: .connecting
        case .connected: .connected
        case .waiting: .offline
        case .needsToken, .authenticationFailed, .failed: .needsAttention
        }
    }

    private static func remoteEntity(
        _ entity: HomeAssistantEntity, section: String?, device: String?, in state: HomeAssistantFeature.State
    ) -> RemoteHomeAssistantEntity {
        let control: RemoteHomeAssistantEntity.Control = switch entity.control {
        case .toggle, .light(dimmable: false): .toggle
        case .light(dimmable: true): .dimmableLight
        case .run: .run
        case .press: .press
        case .readOnly: .readOnly
        }
        let text = switch entity.state {
        case .on: "on"
        case .off: "off"
        case .unavailable: "unavailable"
        case .unknown: "unknown"
        case let .other(value): value
        }
        return .init(
            id: entity.id.rawValue,
            name: entity.name,
            state: text,
            unit: entity.attributes.unit,
            deviceClass: entity.attributes.deviceClass,
            section: section,
            device: device,
            symbol: state.symbolName(of: entity.id),
            control: control,
            brightness: control == .dimmableLight ? state.brightnessPercent(of: entity.id) : nil,
            isSelected: state.selected.contains(entity.id),
            canOperate: state.canOperate(entity.id)
        )
    }
}
