import ComposableArchitecture
import RemoteCore
import SwiftUI

/// The devices by area and device, with the search above them. One column, two on a wide iPad.
struct RemoteHomeAssistantListView: View {
    @Bindable var store: StoreOf<RemoteHomeAssistantFeature>
    /// `.list` or `.noMatches`.
    let page: RemoteHomeAssistantPage

    @Environment(\.remotePageBottomInset) private var bottomInset
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0

    private var columns: Int {
        horizontalSizeClass == .regular && width >= 700 && dynamicTypeSize.isAccessibilitySize == false ? 2 : 1
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                RemoteHomeAssistantSearchField(text: $store.searchQuery.sending(\.searchQueryChanged))
                if case let .list(_, notice?) = page { RemoteHomeAssistantNoticeCard(notice: notice) }
                if store.isEntitled == false { RemoteHomeAssistantPlusCard() }
                if case let .list(sections, _) = page {
                    ForEach(RemoteHomeAssistantListRow.rows(sections, columns: columns)) { row in
                        // One root view per row, so that the stack creates only the visible ones.
                        VStack(spacing: 0) { view(for: row) }
                    }
                } else {
                    ContentUnavailableView("No matching devices", systemImage: "magnifyingglass")
                }
            }
            // The card shadows stay inside the scroll view.
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, bottomInset + 16)
            .frame(maxWidth: columns == 2 ? 960 : 700)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder
    private func view(for row: RemoteHomeAssistantListRow) -> some View {
        switch row {
        case let .area(section):
            RemoteHomeAssistantAreaHeader(
                title: section.title,
                isCollapsed: section.isCollapsed,
                canCollapse: store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ) {
                store.send(.sectionToggled(section.id), animation: reduceMotion ? nil : .snappy)
            }
        case let .device(_, title):
            deviceHeader(title)
        case let .cards(entities, isSeparated):
            HStack(alignment: .top, spacing: 12) {
                ForEach(entities) { entity in
                    card(for: entity)
                }
                ForEach(entities.count..<max(columns, entities.count), id: \.self) { _ in
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                }
            }
            .padding(.top, isSeparated ? 12 : 0)
        case let .devices(groups):
            HStack(alignment: .top, spacing: 12) {
                ForEach(groups) { group in
                    VStack(spacing: 12) {
                        deviceHeader(group.title ?? "")
                        ForEach(group.entities) { card(for: $0) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func deviceHeader(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func card(for entity: RemoteHomeAssistantEntity) -> some View {
        RemoteHomeAssistantEntityCard(
            tile: store.state.row(for: entity),
            control: entity.control,
            onAction: { store.send(.actionTapped(entityID: entity.id, $0)) },
            onBrightnessChange: { store.send(.brightnessChanged(entityID: entity.id, percent: $0)) },
            onBrightnessCommit: { store.send(.brightnessCommitted(entityID: entity.id)) }
        )
    }
}
