import SwiftUI

/// A small glass badge with a full-size hit area, composited independently above its card.
struct RemoteCustomizeRemoveButton: View {
    let remove: () -> Void

    var body: some View {
        RemoteCustomizeGlassBoundary {
            Button(action: remove) {
                Image(systemName: "minus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.primary)
                    .frame(width: 24, height: 24)
                    .modifier(RemoveBadgeSurface())
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove"))
        }
    }
}

private struct RemoveBadgeSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(.background, in: Circle())
                .overlay { Circle().strokeBorder(.primary.opacity(0.25)) }
        } else if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: .circle)
        } else {
            content.background(.regularMaterial, in: Circle())
                .overlay { Circle().strokeBorder(.primary.opacity(0.15)) }
        }
    }
}
