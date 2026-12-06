import SwiftUI

/// One-time card explaining that the page tabs moved to the right edge.
struct RemotePageTabBarHint: View {
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isNudged = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Page Tabs Moved", systemImage: "sidebar.right")
                    .font(.headline)
                Text("Swipe left from the right edge of the screen to switch pages.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Got It", action: onDismiss)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: 44)
            }
            Image(systemName: "chevron.left")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .offset(x: isNudged ? -4 : 2)
                .accessibilityHidden(true)
        }
        .padding(14)
        .frame(maxWidth: 280)
        .background { cardBackground }
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.primary.opacity(0.10)) }
        .padding(.trailing, 28)
        .accessibilityElement(children: .contain)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true),
            value: isNudged
        )
        .onAppear { isNudged = reduceMotion == false }
    }

    @ViewBuilder
    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        if reduceTransparency {
            shape.fill(Color(.systemBackground))
        } else if #available(iOS 26, *) {
            shape.fill(.clear).glassEffect(.regular, in: shape)
        } else {
            shape.fill(.regularMaterial)
        }
    }
}
