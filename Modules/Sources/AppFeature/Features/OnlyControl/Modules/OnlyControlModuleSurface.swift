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
        // min and max together make the frame take exactly the grid cell's size, whatever the content asks for;
        // content that is too tall is clipped instead of spilling into the next row.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .onlyControlModuleBackground()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
