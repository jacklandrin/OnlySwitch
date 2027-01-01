#if os(macOS)
import SwiftUI

/// The card behind a group of controls: Liquid Glass where available.
struct HomeAssistantSurface: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 14))
        } else {
            content.background(.regularMaterial, in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.08)))
        }
    }
}

/// A short note with a symbol.
struct HomeAssistantNotice: View {
    let key: String
    var symbol = "exclamationmark.triangle"

    var body: some View {
        Label(key.localized(), systemImage: symbol)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
