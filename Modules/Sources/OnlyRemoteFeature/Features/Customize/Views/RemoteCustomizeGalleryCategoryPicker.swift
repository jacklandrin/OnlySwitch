import SwiftUI

/// All sources remain visible above the scrolling results. Accessibility text may scroll this header.
struct RemoteCustomizeGalleryCategoryPicker: View {
    @Binding var selection: RemoteCustomizeGalleryCategory
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    ScrollView(.vertical) {
                        RemoteCustomizeGalleryCategoryGrid(selection: $selection)
                    }
                    .frame(height: 180)
                } else {
                    RemoteCustomizeGalleryCategoryGrid(selection: $selection)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .onChange(of: selection) { _, selected in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    proxy.scrollTo(selected, anchor: .center)
                }
            }
        }
    }
}

#Preview {
    RemoteCustomizeGalleryCategoryPicker(selection: .constant(.systemStatus))
}
