import ComposableArchitecture
import SwiftUI

/// The "Add Controls" sheet: everything from the other tabs that is not placed yet.
struct RemoteCustomizeGalleryView: View {
    @Bindable var store: StoreOf<RemoteCustomizeFeature>
    let isEntitled: Bool
    @State private var selectedCategory = RemoteCustomizeGalleryCategory.builtIn

    var body: some View {
        VStack(spacing: 0) {
            RemoteCustomizeGalleryCategoryPicker(selection: $selectedCategory)
            Divider()
            List {
                Section {
                    if filteredItems.isEmpty {
                        emptyState
                            .listRowBackground(Color.clear)
                    }
                    ForEach(filteredItems) { item in
                        Button {
                            store.send(.addTapped(item), animation: .snappy)
                        } label: {
                            HStack(spacing: 12) {
                                RemoteCustomizeGalleryItemIcon(item: item)
                                Text(verbatim: item.title)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 8)
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityLabel(Text("Add \(item.title)"))
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text(verbatim: selectedCategory.title)
                        if selectedCategory.plusFeature != nil { RemotePlusBadge() }
                    }
                } footer: {
                    if selectedCategory.plusFeature != nil, isEntitled == false {
                        Text("You can add these now. Using them requires OnlyRemote Plus.")
                    }
                }
            }
            // A newly selected source always starts at its first result, without resetting the search.
            .id(selectedCategory)
        }
        .searchable(text: $store.searchQuery.sending(\.searchQueryChanged))
        .navigationTitle("Add Controls")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { store.send(.galleryDismissed) }
            }
        }
    }

    /// Home Assistant says why it offers nothing, or that the Mac has not answered yet.
    @ViewBuilder
    private var emptyState: some View {
        let offersNoDevice = selectedCategory == .homeAssistant && store.searchQuery.isEmpty
            && store.catalog.items.contains { $0.kind.category == .homeAssistant } == false
        if offersNoDevice == false {
            ContentUnavailableView.search
        } else if let notice = store.catalog.homeAssistantNoticeKey {
            ContentUnavailableView {
                Label("Home Assistant", systemImage: "house")
            } description: {
                Text(LocalizedStringKey(notice))
            }
        } else {
            ProgressView()
                .accessibilityLabel(Text("Loading"))
                .frame(maxWidth: .infinity)
        }
    }

    private var filteredItems: [RemoteCustomizeCatalogItem] {
        store.catalog.items(
            in: selectedCategory,
            excluding: Set(store.layout?.entries.map(\.id) ?? []),
            query: store.searchQuery
        )
    }
}

private struct RemoteCustomizeGalleryItemIcon: View {
    let item: RemoteCustomizeCatalogItem

    var body: some View {
        Group {
            if case let .agentUsage(agent) = item.kind {
                RemoteCustomizeAgentLogo(agent: agent, side: 24)
                    .foregroundStyle(.tint)
            } else {
                ControlTileIconView(icon: item.icon, isShortcut: item.isShortcut, tint: .accentColor)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}
