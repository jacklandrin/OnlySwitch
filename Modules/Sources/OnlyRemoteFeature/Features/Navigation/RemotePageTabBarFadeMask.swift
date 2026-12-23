import SwiftUI

/// Mask for the tab bar's items that fades an end with more items scrolled out of sight.
/// Fully opaque when neither end has more.
struct RemotePageTabBarFadeMask: View {
    private static let fadeLength: CGFloat = 24

    let scroll: RemotePageTabBarScroll
    let scrollOffset: CGFloat

    var body: some View {
        let length = scroll.viewportHeight > 0 ? min(Self.fadeLength / scroll.viewportHeight, 0.5) : 0
        LinearGradient(
            stops: [
                .init(color: .black.opacity(opacity(hiddenLength: scrollOffset)), location: 0),
                .init(color: .black, location: length),
                .init(color: .black, location: 1 - length),
                .init(color: .black.opacity(opacity(hiddenLength: scroll.maximumOffset - scrollOffset)), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Fades in gradually as items scroll out of sight, so the fade doesn't pop at the ends.
    private func opacity(hiddenLength: CGFloat) -> CGFloat {
        1 - min(max(hiddenLength / Self.fadeLength, 0), 1)
    }
}
