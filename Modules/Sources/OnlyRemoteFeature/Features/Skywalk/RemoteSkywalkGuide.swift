import SwiftUI

/// One-time card that introduces the Skywalk button and turns it on.
struct RemoteSkywalkGuide: View {
    let onTurnOn: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Scrolls only when large text does not fit; the buttons below stay on screen.
            ViewThatFits(in: .vertical) {
                introduction
                ScrollView { introduction }
                    .scrollBounceBehavior(.basedOnSize)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { buttons }
                VStack(alignment: .leading, spacing: 4) { buttons }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .frame(maxWidth: 420)
        .background { cardBackground }
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.primary.opacity(0.10)) }
        .clipShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title
                    RemotePlusBadge()
                }
                VStack(alignment: .leading, spacing: 6) {
                    title
                    RemotePlusBadge()
                }
            }
            Text("Hold a button and speak. Your Mac listens through this device, and Skywalk answers on the Mac.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View {
        Label("Talk to Skywalk from This Device", systemImage: "mic.fill")
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: onTurnOn) {
            Text("Turn On").frame(minHeight: 30)
        }
        .buttonStyle(.borderedProminent)
        .frame(minHeight: 44)
        Button(action: onDismiss) {
            Text("Not Now").frame(minHeight: 30)
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        if reduceTransparency {
            shape.fill(Color(.systemBackground))
        } else if #available(iOS 26, *) {
            shape.fill(.clear).glassEffect(.regular, in: shape)
        } else {
            shape.fill(.regularMaterial)
        }
    }
}
