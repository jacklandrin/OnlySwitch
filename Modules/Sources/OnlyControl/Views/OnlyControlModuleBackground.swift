import SwiftUI

/// Liquid Glass on macOS 26, a regular material elsewhere. Light and dark safe.
struct OnlyControlModuleBackground: ViewModifier {
    var isActive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        if #available(macOS 26.0, *) {
            content.glassEffect(isActive ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: shape)
        } else {
            content
                .background(isActive ? AnyShapeStyle(Color.accentColor.opacity(0.85)) : AnyShapeStyle(.regularMaterial), in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.08)))
        }
    }
}

public extension View {
    func onlyControlModuleBackground(isActive: Bool = false) -> some View {
        modifier(OnlyControlModuleBackground(isActive: isActive))
    }
}
