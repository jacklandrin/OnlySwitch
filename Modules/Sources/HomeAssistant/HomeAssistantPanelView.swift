#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

/// The tab: status and the ticked devices by area.
public struct HomeAssistantPanelView: View {
    let store: StoreOf<HomeAssistantFeature>
    @State private var collapsed: Set<HomeAssistantSection.Kind> = []
    private let compact: Bool
    private let managesScrolling: Bool
    private let openSettings: () -> Void

    public init(
        store: StoreOf<HomeAssistantFeature>,
        compact: Bool = false,
        managesScrolling: Bool = true,
        openSettings: @escaping () -> Void = {}
    ) {
        self.store = store
        self.compact = compact
        self.managesScrolling = managesScrolling
        self.openSettings = openSettings
    }

    private var margin: CGFloat { compact ? 12 : 24 }
    private var spacing: CGFloat { compact ? 10 : 14 }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: spacing) {
                header
                if store.phase != .connected {
                    HomeAssistantStatusView(store: store, openSettings: openSettings)
                        .padding(12)
                        .modifier(HomeAssistantSurface())
                }
            }
            .modifier(column)
            .padding(.top, margin)
            // The margins are inside the scroll view: it clips, and the cards have edges and shadows outside.
            if managesScrolling {
                ScrollView { content }
            } else {
                content
            }
        }
        .frame(maxHeight: managesScrolling ? .infinity : nil, alignment: .top)
        .homeAssistantHost(store)
    }

    private var content: some View {
        list
            .modifier(column)
            .padding(.top, spacing)
            .padding(.bottom, margin)
    }

    private var column: HomeAssistantColumn { HomeAssistantColumn(margin: margin) }

    private var header: some View {
        HStack {
            Label("Home Assistant".localized(), systemImage: "house")
                .font(compact ? .headline : .title2.bold())
            Spacer(minLength: 8)
            Button("Refresh".localized(), systemImage: "arrow.clockwise") { store.send(.refreshTapped) }
                .labelStyle(.iconOnly)
                .help("Refresh".localized())
                .disabled(store.phase != .connected)
            Button("Open Settings".localized(), systemImage: "gear", action: openSettings)
                .labelStyle(.iconOnly)
                .help("Open Settings".localized())
        }
    }

    @ViewBuilder
    private var list: some View {
        if let emptyState = store.tabEmptyState {
            ContentUnavailableView {
                Label(HomeAssistantStrings.key(for: emptyState).localized(), systemImage: "house")
            } actions: {
                Button("Choose Devices".localized(), action: openSettings)
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(store.tabSections) { section in
                    HomeAssistantSectionView(
                        store: store,
                        section: section,
                        isExpanded: !collapsed.contains(section.kind),
                        toggle: { collapsed.formSymmetricDifference([section.kind]) }
                    )
                }
            }
        }
    }
}

/// The centred column of the tab with its side margins.
private struct HomeAssistantColumn: ViewModifier {
    let margin: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, margin)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
    }
}
#endif
