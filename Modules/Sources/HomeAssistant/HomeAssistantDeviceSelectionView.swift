#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

/// The choice of the entities in the tab: search, and every entity by area and device.
///
/// Its body is not wrapped in a stack, so that all rows are children of the lazy stack around it. A home can
/// have thousands of entities; the rows have no glass and there is no second scroll view.
struct HomeAssistantDeviceSelectionView: View {
    let store: StoreOf<HomeAssistantFeature>
    @Binding var collapsed: Set<HomeAssistantSection.Kind>

    var body: some View {
        options
            .padding(.top, 18)
        let isSearching = !store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let sections = store.settingsSections
        if sections.isEmpty {
            Text(emptyKey(isSearching: isSearching).localized())
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(16)
        }
        ForEach(sections) { section in
            let isExpanded = isSearching || !collapsed.contains(section.kind)
            Section {
                if isExpanded {
                    ForEach(section.groups, id: \.deviceID) { group in
                        if let title = group.title {
                            HomeAssistantGroupCheckbox(store: store, section: section.kind, group: group, title: title)
                        }
                        ForEach(group.entities) { entity in
                            HomeAssistantSelectionRow(store: store, id: entity.id, isInGroup: group.title != nil)
                        }
                    }
                }
            } header: {
                HomeAssistantSectionHeader(
                    title: section.title, isExpanded: isExpanded,
                    toggle: {
                        // A search shows every section, so a click must not change what follows it unseen.
                        if !isSearching { collapsed.formSymmetricDifference([section.kind]) }
                    }
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Devices".localized())
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            TextField(
                "Search Devices".localized(),
                text: Binding(get: { store.query }, set: { store.send(.queryChanged($0)) })
            )
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Search Devices".localized())
            Toggle(
                "Show hidden and diagnostic entities".localized(),
                isOn: Binding(get: { store.showsHidden }, set: { store.send(.showsHiddenChanged($0)) })
            )
            .toggleStyle(.switch)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(HomeAssistantSurface())
    }

    private func emptyKey(isSearching: Bool) -> String {
        if isSearching { return "No matching devices" }
        switch store.phase {
        case .connected: return "No devices found"
        case .connecting, .authenticating: return "Connecting…"
        case .loading: return "Loading devices…"
        default: return "Not connected"
        }
    }
}
#endif
