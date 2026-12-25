import SwiftUI

/// Vertical capsule of page icons that lives at the trailing screen edge.
struct RemotePageTabBar: View {
    static let itemSize: CGFloat = 44
    /// Smallest item height used to fit every tab on a short screen. When even this overflows (landscape),
    /// the items return to `itemSize` and the column scrolls (`RemotePageTabBarScroll`).
    static let minimumItemHeight: CGFloat = 30
    static let padding: CGFloat = 6
    static let spacing: CGFloat = 4
    static let width: CGFloat = itemSize + padding * 2
    /// Bottom breathing room for pages now that the bar moved to the right edge.
    nonisolated static let contentBottomInset: CGFloat = 24

    let selection: RemoteAppPage
    /// The page drawn as selected: the scrub preview while scrubbing, otherwise `selection`.
    var highlighted: RemoteAppPage?
    var configuration = RemoteTabConfiguration()
    let scroll: RemotePageTabBarScroll
    var scrollOffset: CGFloat = 0
    var isRevealed = true
    /// VoiceOver focus reached an item, which may be scrolled out of sight.
    var onFocus: (RemoteAppPage) -> Void = { _ in }
    /// Accessibility activation of an item; touches are handled by the container's single drag gesture.
    let select: (RemoteAppPage) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AccessibilityFocusState private var focusedPage: RemoteAppPage?

    var body: some View {
        // No scroll view, so scrubbing never competes with one: the container moves the items itself.
        items
        // Keeps the items' highlight animation from also animating the scroll offset.
        .geometryGroup()
        .offset(y: -scrollOffset)
        .frame(width: Self.width, height: scroll.viewportHeight, alignment: .top)
        .mask { RemotePageTabBarFadeMask(scroll: scroll, scrollOffset: scrollOffset) }
        .background { barBackground }
        .overlay {
            Capsule().strokeBorder(
                Color.primary.opacity(contrast == .increased ? 0.35 : 0.10),
                lineWidth: contrast == .increased ? 2 : 1
            )
        }
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.10), radius: 10, x: -3)
        .sensoryFeedback(.selection, trigger: highlightedPage) { _, _ in isRevealed }
        .onChange(of: focusedPage) { _, page in
            if let page { onFocus(page) }
        }
    }

    private var items: some View {
        VStack(spacing: Self.spacing) {
            ForEach(configuration.visiblePages, id: \.self) { page in
                RemotePageTabBarItem(
                    page: page,
                    isHighlighted: highlightedPage == page,
                    isSelected: selection == page,
                    height: scroll.itemHeight
                ) { select(page) }
                    .accessibilityFocused($focusedPage, equals: page)
            }
        }
        .padding(Self.padding)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: highlightedPage)
    }

    private var highlightedPage: RemoteAppPage { highlighted ?? selection }

    @ViewBuilder
    private var barBackground: some View {
        if reduceTransparency {
            Capsule().fill(Color(.systemBackground))
        } else if #available(iOS 26, *) {
            Capsule().fill(.clear).glassEffect(.regular, in: .capsule)
        } else {
            Capsule().fill(.regularMaterial)
        }
    }
}

extension EnvironmentValues {
    /// Bottom breathing room of a page; more while the Skywalk button floats over it.
    @Entry var remotePageBottomInset: CGFloat = RemotePageTabBar.contentBottomInset
}
