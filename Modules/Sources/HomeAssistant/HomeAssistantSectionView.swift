#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

/// One area. Its rows are direct children of the lazy stack around it.
struct HomeAssistantSectionView: View {
    let store: StoreOf<HomeAssistantFeature>
    let section: HomeAssistantSection
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        Section {
            if isExpanded {
                ForEach(section.groups, id: \.deviceID) { group in
                    if let title = group.title {
                        Text(title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.top, 4)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(group.entities) { entity in
                        HomeAssistantEntityRow(store: store, id: entity.id)
                    }
                }
            }
        } header: {
            HomeAssistantSectionHeader(title: section.title, isExpanded: isExpanded, toggle: toggle)
        }
    }
}

/// The name of an area. Clicking it shows or hides what is in it.
struct HomeAssistantSectionHeader: View {
    /// `nil` for the devices without an area.
    let title: String?
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption.weight(.semibold))
                    .frame(width: 12)
                    .accessibilityHidden(true)
                Text(title ?? "Other Devices".localized())
                    .font(.headline)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue((isExpanded ? "Expanded" : "Collapsed").localized())
    }
}
#endif
