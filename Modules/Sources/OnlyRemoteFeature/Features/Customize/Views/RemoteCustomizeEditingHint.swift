import SwiftUI

/// Inline education; it never blocks the controls or consumes taps elsewhere on the page.
struct RemoteCustomizeEditingHint: View {
    let onDismiss: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Customize Your Controls")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Touch and hold the screen to edit your controls. Tap an empty area to finish editing.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onDismiss) {
                Text("Got It").frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(reduceTransparency ? AnyShapeStyle(.background) : AnyShapeStyle(.regularMaterial),
                    in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }
}

#Preview {
    RemoteCustomizeEditingHint(onDismiss: {}).padding()
}
