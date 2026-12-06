import SwiftUI

/// Invisible full-height touch strip at the physical trailing edge, with a small grabber.
struct RemotePageTabBarEdgeStrip<G: Gesture>: View {
    let width: CGFloat
    let gesture: G
    let onShow: () -> Void

    var body: some View {
        Capsule()
            .fill(.secondary)
            .frame(width: 4, height: 40)
            .padding(.trailing, 2)
            .frame(width: width, alignment: .trailing)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(gesture)
            // Before the full-size frame below, so the VoiceOver element covers only the strip.
            .accessibilityElement()
            .accessibilityLabel("Show Page Tabs")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onShow() }
            // Expand to the physical edge so the strip starts under the trailing safe area.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .ignoresSafeArea(edges: .trailing)
    }
}
