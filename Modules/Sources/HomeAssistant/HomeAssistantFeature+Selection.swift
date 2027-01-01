import ComposableArchitecture
import Foundation

/// How much of what a device group lists is ticked. Activating `some` ticks everything.
public enum HomeAssistantGroupSelection: Equatable, Sendable {
    case none, some, all
}

/// Why the tab has nothing to show although it is connected.
public enum HomeAssistantTabEmptyState: Equatable, Sendable {
    /// Nothing is ticked.
    case noneSelected
    /// Home Assistant has none of the ticked entities.
    case noneFound
}

extension HomeAssistantFeature.State {
    /// Counts only the entities in `group`, so what a search or the hidden option leaves out has no influence.
    public func selection(of group: HomeAssistantDeviceGroup) -> HomeAssistantGroupSelection {
        let ticked = group.entities.count { selected.contains($0.id) }
        if ticked == 0 { return .none }
        return ticked == group.entities.count ? .all : .some
    }

    /// `nil` while the tab lists something, and without a connection, which has its own message.
    public var tabEmptyState: HomeAssistantTabEmptyState? {
        guard phase == .connected, tabSections.isEmpty else { return nil }
        return selected.isEmpty ? .noneSelected : .noneFound
    }
}

extension HomeAssistantFeature {
    func entitySelectionToggled(_ id: HomeAssistantEntityID, _ state: inout State) -> EffectOf<Self> {
        guard state.home.entities[id] != nil else { return .none }
        return select(state.selected.symmetricDifference([id]), &state)
    }

    func groupSelectionToggled(
        section: HomeAssistantSection.Kind, deviceID: String?, _ state: inout State
    ) -> EffectOf<Self> {
        guard let listed = state.settingsSections.first(where: { $0.kind == section }),
              let group = listed.groups.first(where: { $0.deviceID == deviceID })
        else { return .none }
        let ids = Set(group.entities.map(\.id))
        let selected = state.selection(of: group) == .all
            ? state.selected.subtracting(ids)
            : state.selected.union(ids)
        return select(selected, &state)
    }

    /// Stored here and not in an effect, so that quick clicks are stored in their order.
    private func select(_ selected: Set<HomeAssistantEntityID>, _ state: inout State) -> EffectOf<Self> {
        state.selected = selected
        state.updateSettingsSections()
        state.updateTabSections()
        settingsClient.setSelectedEntities(selected)
        return .none
    }
}
