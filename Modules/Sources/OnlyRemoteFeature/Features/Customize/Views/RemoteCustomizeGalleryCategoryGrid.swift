import SwiftUI

struct RemoteCustomizeGalleryCategoryGrid: View {
    @Binding var selection: RemoteCustomizeGalleryCategory
    @ScaledMetric(relativeTo: .caption) private var minimumWidth = 100.0

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: 8)], spacing: 8) {
            ForEach(RemoteCustomizeGalleryCategory.allCases) { category in
                Button {
                    selection = category
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: category.title)
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        if category.plusFeature != nil {
                            if selection == category {
                                Text("Plus")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(.white.opacity(0.18), in: Capsule())
                                    .accessibilityHidden(true)
                            } else {
                                RemotePlusBadge().accessibilityHidden(true)
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(selection == category ? Color.white : Color.primary)
                    .background(selection == category ? Color.accentColor : Color.secondary.opacity(0.12), in: .rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: category.title))
                .accessibilityAddTraits(selection == category ? .isSelected : [])
                .id(category)
            }
        }
    }
}

#Preview {
    RemoteCustomizeGalleryCategoryGrid(selection: .constant(.builtIn))
        .padding()
}
