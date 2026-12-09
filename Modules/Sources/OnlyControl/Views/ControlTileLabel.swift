import AppKit
import SwiftUI

/// Icon plate, title and subtitle of a wide or large control tile.
struct ControlTileLabel: View {
    let viewState: ControlItemViewState
    let isLarge: Bool
    let isActive: Bool

    var body: some View {
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            icon
                .frame(width: isLarge ? 44 : 36, height: isLarge ? 44 : 36)
                .background(isActive ? AnyShapeStyle(.white.opacity(0.3)) : AnyShapeStyle(.quaternary), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(viewState.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(isLarge ? 2 : 1)
                if let subtitle = viewState.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(isActive ? .white.opacity(0.8) : .secondary)
                        .lineLimit(isLarge ? 2 : 1)
                }
            }
        }
        .foregroundStyle(isActive ? .white : .primary)
    }

    @ViewBuilder
    private var icon: some View {
        if let image = NSImage(data: viewState.iconData) {
            Image(nsImage: image)
                .renderingMode(viewState.usesTemplateIconRendering ? .template : .original)
                .resizable().scaledToFit()
                .padding(8)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "switch.2").accessibilityHidden(true)
        }
    }
}
