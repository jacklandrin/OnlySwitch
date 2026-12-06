import ComposableArchitecture
import SwiftUI

struct RemoteTrackpadView: View {
    let store: StoreOf<RemoteTrackpadFeature>
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private static let cornerRadius: CGFloat = 28

    var body: some View {
        VStack(spacing: 12) {
            banner
            surface
            Text("Tap to click · Two fingers to scroll or right-click · Pinch to zoom · Three fingers for Mission Control and Spaces")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, RemotePageTabBar.contentBottomInset + 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Trackpad")
    }

    @ViewBuilder
    private var banner: some View {
        if store.isActive == false {
            bannerLabel(Text("Connect to your Mac to use the trackpad."), symbol: "wifi.slash")
        } else if let message = store.availabilityMessage {
            bannerLabel(Text(verbatim: message), symbol: "exclamationmark.triangle.fill")
        } else if store.status?.accessibilityGranted == false {
            VStack(spacing: 8) {
                bannerLabel(
                    Text("Allow OnlySwitch in Accessibility on your Mac to use the trackpad."),
                    symbol: "hand.raised.fill"
                )
                Button("Check Again") { store.send(.checkAgainTapped) }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func bannerLabel(_ text: Text, symbol: String) -> some View {
        Label {
            text
        } icon: {
            Image(systemName: symbol)
        }
        .font(.footnote)
        .foregroundStyle(.orange)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var surface: some View {
        ZStack {
            surfaceBackground
            RemoteTrackpadSurface(
                isPagingLocked: store.isVisible,
                onGestures: { store.send(.gestures($0)) }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius).stroke(.primary.opacity(0.08), lineWidth: 1)
        }
        .opacity(store.canControl ? 1 : 0.5)
        .allowsHitTesting(store.canControl)
        .aspectRatio(horizontalSizeClass == .regular ? 16.0 / 10.0 : nil, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Trackpad"))
        .accessibilityHint(Text("Use touch gestures to control the Mac pointer."))
        .accessibilityAddTraits(.allowsDirectInteraction)
    }

    @ViewBuilder
    private var surfaceBackground: some View {
        if #available(iOS 26, *), reduceTransparency == false {
            Color.clear.glassEffect(.regular, in: .rect(cornerRadius: Self.cornerRadius))
        } else if reduceTransparency {
            Color(.secondarySystemBackground)
        } else {
            Rectangle().fill(.ultraThinMaterial)
        }
    }
}
