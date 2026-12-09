import SwiftUI

/// Common frame of the summary modules: padding, glass or material background, a11y grouping.
struct OnlyControlModuleSurface<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onlyControlModuleBackground()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
