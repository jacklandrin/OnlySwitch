import Extensions
import SwiftUI

enum SystemMonitorTileMetrics {
    static let spacing: CGFloat = 8
    static let padding: CGFloat = 9
    static let contentSpacing: CGFloat = 5
    static let cornerRadius: CGFloat = 12
    static let sparklineHeight: CGFloat = 28
}

extension View {
    /// The surface shared by every tile. It fills the offered height, so paired tiles match.
    func systemMonitorTileSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: SystemMonitorTileMetrics.cornerRadius)
        return padding(SystemMonitorTileMetrics.padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                shape.fill(
                    LinearGradient(
                        colors: [.primary.opacity(0.065), .primary.opacity(0.025)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay {
                shape.strokeBorder(.primary.opacity(0.09), lineWidth: 1)
            }
    }
}

extension ShapeStyle where Self == Color {
    static func systemMonitorProcessor(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(red: 0.20, green: 0.68, blue: 1) : .accentColor
    }
}

extension String {
    func localizedFormat(_ arguments: CVarArg...) -> String {
        String(format: localized(), locale: Locale.current, arguments: arguments)
    }
}
