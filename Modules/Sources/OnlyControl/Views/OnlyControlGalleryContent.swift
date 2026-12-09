import ComposableArchitecture
import Extensions
import SwiftUI

/// Category sections of modules that can still be added, or an empty state.
struct OnlyControlGalleryContent: View {
    let store: StoreOf<OnlyControlLayoutFeature>

    var body: some View {
        let sections = store.gallery
        if sections.isEmpty {
            ContentUnavailableView(
                (store.searchQuery.isEmpty ? "All Controls Added" : "No Matching Controls").localized(),
                systemImage: store.searchQuery.isEmpty ? "checkmark.circle" : "magnifyingglass"
            )
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 18) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(section.category.titleKey.localized())
                                .font(.caption).foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                ForEach(section.entries) { entry in
                                    OnlyControlGalleryCard(entry: entry) { store.send(.addTapped(entry.kind)) }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}
