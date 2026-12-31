#if os(macOS)
import Extensions
import SwiftUI

struct MenuBarSpacingSurface: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 14))
        } else {
            content.background(.regularMaterial, in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.08)))
        }
    }
}

struct MenuBarSpacingNotice: View {
    let key: String
    var symbol = "exclamationmark.triangle"

    var body: some View {
        Label(key.localized(), systemImage: symbol)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Buttons side by side, or stacked when a translation is too long for that.
struct MenuBarSpacingButtonRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
            VStack(alignment: .leading, spacing: 8) { content }
        }
    }
}

struct MenuBarSpacingAppIcon: View {
    let image: Image?

    var body: some View {
        (image ?? Image(systemName: "app.dashed"))
            .resizable()
            .scaledToFit()
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
}
#endif
