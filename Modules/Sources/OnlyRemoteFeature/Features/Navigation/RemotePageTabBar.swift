import SwiftUI

/// Vertical capsule of page icons that lives at the trailing screen edge.
struct RemotePageTabBar: View {
    static let itemSize: CGFloat = 44
    /// Smallest item height when many tabs must fit a short screen (landscape). This trades the 44pt
    /// minimum for showing every tab without a scroll view; the vertical scrub keeps them easy to hit.
    static let minimumItemHeight: CGFloat = 30
    static let padding: CGFloat = 6
    static let spacing: CGFloat = 4
    static let width: CGFloat = itemSize + padding * 2
    /// Bottom breathing room for pages now that the bar moved to the right edge.
    static let contentBottomInset: CGFloat = 24

    let selection: RemoteAppPage
    /// The page drawn as selected: the scrub preview while scrubbing, otherwise `selection`.
    var highlighted: RemoteAppPage?
    var configuration = RemoteTabConfiguration()
    var itemHeight: CGFloat = itemSize
    var isRevealed = true
    /// Accessibility activation of an item; touches are handled by the container's single drag gesture.
    let select: (RemoteAppPage) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // No scroll view: a vertical drag scrubs the items, so they shrink to fit short screens instead.
        items
        .frame(width: Self.width)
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
    }

    private var items: some View {
        VStack(spacing: Self.spacing) {
            ForEach(configuration.visiblePages, id: \.self) { page in
                RemotePageTabBarItem(
                    page: page,
                    isHighlighted: highlightedPage == page,
                    isSelected: selection == page,
                    height: itemHeight
                ) { select(page) }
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
