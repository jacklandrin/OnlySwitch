import SwiftUI

/// One icon cell of the page tab bar. Touches (tap and vertical scrub) are handled by
/// `RemotePageTabBarContainer`'s single drag gesture, so the cell is not a `Button`: a button
/// would also fire when a scrub is released over it. VoiceOver still sees a button per page.
struct RemotePageTabBarItem: View {
    let page: RemoteAppPage
    let isHighlighted: Bool
    let isSelected: Bool
    var height: CGFloat = RemotePageTabBar.itemSize
    let action: () -> Void

    var body: some View {
        Label { Text(page.title) } icon: { RemoteAppPageIcon(page: page) }
            .labelStyle(.iconOnly)
            .font(.body.weight(.semibold))
            .foregroundStyle(isHighlighted ? .primary : .secondary)
            .frame(width: RemotePageTabBar.itemSize, height: height)
            .background {
                if isHighlighted {
                    Capsule()
                        .fill(Color.accentColor.opacity(0.18))
                        .overlay { Capsule().stroke(Color.accentColor.opacity(0.45)) }
                }
            }
            .contentShape(Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(page.title))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint("Shows this page")
            .accessibilityAction { action() }
    }
}
