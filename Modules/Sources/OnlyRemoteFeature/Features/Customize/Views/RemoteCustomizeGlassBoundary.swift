import SwiftUI

/// Resolves glass locally before outer editing overlays are composited.
/// Card content and edit controls use distinct boundaries so card glass cannot cover the controls.
struct RemoteCustomizeGlassBoundary<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 26, *), reduceTransparency == false {
            GlassEffectContainer(spacing: 0) { content }
        } else {
            content
        }
    }
}
