import SwiftUI

/// Card background for a module: Liquid Glass on iOS 26, material before, opaque with Reduce Transparency.
struct RemoteCustomizeModuleSurface: ViewModifier {
    static let cornerRadius: CGFloat = 20
    var isHighlighted = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        let surface = content
            .background { background(shape) }
            .contentShape(shape)
        // Glass goes on the module itself (as on the Controls tab) so it renders behind the
        // content. A glass-backed `Color.clear` background inside the grid's
        // `GlassEffectContainer` is merged into the container's glass layer and drawn on top.
        if isHighlighted == false, reduceTransparency == false, #available(iOS 26, *) {
            // Native glass supplies its own rim; an extra stroke produces a second moving outline.
            surface
                .overlay { if contrast == .increased { border(shape) } }
                .glassEffect(.regular, in: shape)
        } else {
            surface.overlay { border(shape) }
        }
    }

    @ViewBuilder
    private func background(_ shape: RoundedRectangle) -> some View {
        if isHighlighted {
            shape.fill(Color.accentColor.opacity(reduceTransparency ? 1 : 0.85))
        } else if reduceTransparency {
            shape.fill(colorScheme == .dark ? Color(red: 0.12, green: 0.12, blue: 0.13) : .white)
        } else if #available(iOS 26, *) {
            Color.clear
        } else {
            shape.fill(.thinMaterial)
        }
    }

    private func border(_ shape: RoundedRectangle) -> some View {
        shape.strokeBorder(
            Color.primary.opacity(contrast == .increased ? 0.42 : 0.08),
            lineWidth: contrast == .increased ? 2 : 1
        )
    }
}
