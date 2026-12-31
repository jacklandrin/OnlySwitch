#if os(macOS)
import SwiftUI

/// A strip that looks like the right end of the menu bar, drawn with the chosen spacing.
public struct MenuBarSpacingPreview: View {
    private static let symbols = [
        "wifi", "speaker.wave.2.fill", "battery.75percent", "magnifyingglass", "switch.2", "moon.fill",
    ]
    private let spacing: Int

    public init(spacing: Int) {
        self.spacing = spacing
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                Image(systemName: "apple.logo")
                Spacer(minLength: 16)
                icons
            }
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                icons
            }
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 10)
        .frame(height: 30)
        .frame(maxWidth: .infinity)
        .background(.thinMaterial, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.12)))
        .accessibilityHidden(true)
    }

    private var icons: some View {
        HStack(spacing: CGFloat(spacing)) {
            ForEach(Self.symbols, id: \.self) { symbol in
                Image(systemName: symbol).frame(width: 18)
            }
        }
    }
}
#endif
