import ComposableArchitecture
import SwiftUI

/// The "Add Controls" sheet: everything from the other tabs that is not placed yet.
struct RemoteCustomizeGalleryView: View {
    @Bindable var store: StoreOf<RemoteCustomizeFeature>
    let isEntitled: Bool

    var body: some View {
        List {
            ForEach(store.gallerySections) { section in
                Section {
                    ForEach(section.items) { item in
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
                        Text(section.category.title)
                        if section.category.plusFeature != nil { RemotePlusBadge() }
                    }
                } footer: {
                    if section.category.plusFeature != nil, isEntitled == false {
                        Text("You can add these now. Using them requires OnlyRemote Plus.")
                    }
                }
            }
        }
        .overlay {
            if store.gallerySections.isEmpty { ContentUnavailableView.search }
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
