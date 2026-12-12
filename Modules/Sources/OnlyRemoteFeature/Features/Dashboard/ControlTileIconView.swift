import RemoteCore
import SwiftUI

struct ControlTileIconView: View {
    let icon: RemoteControlDescriptor.Icon
    let isShortcut: Bool
    let tint: Color
    /// The glyph side inside the 34 pt Dashboard box; `nil` fills whatever frame the caller gives.
    var side: CGFloat? = ControlTileView.iconSize

    @State private var decodedImage: UIImage?

    var body: some View {
        Group {
            switch icon {
            case let .systemSymbol(name):
                Image(systemName: name)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(tint)
            case .png:
                if let decodedImage {
                    Image(uiImage: decodedImage)
                        .renderingMode(isShortcut ? .original : .template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(isShortcut ? .primary : tint)
                } else {
                    Image(systemName: "switch.2")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(tint)
                }
            }
        }
        .modifier(IconBox(side: side))
        .accessibilityHidden(true)
        .task(id: pngData) {
            decodedImage = pngData.flatMap(UIImage.init(data:))
        }
    }

    private var pngData: Data? {
        guard case let .png(data) = icon else { return nil }
        return data
    }
}

/// The Dashboard's fixed glyph-in-box sizing, or no fixed size when the caller sizes the icon.
private struct IconBox: ViewModifier {
    let side: CGFloat?

    func body(content: Content) -> some View {
        if let side {
            content.frame(width: side, height: side).frame(width: 34, height: 34)
        } else {
            content
        }
    }
}
