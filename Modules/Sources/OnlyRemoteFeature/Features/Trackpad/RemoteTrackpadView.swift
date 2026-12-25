import ComposableArchitecture
import SwiftUI

struct RemoteTrackpadView: View {
    @Environment(\.remotePageBottomInset) private var bottomInset
    let store: StoreOf<RemoteTrackpadFeature>
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private static let cornerRadius: CGFloat = 28

    var body: some View {
        let options = store.gestureOptions
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        VStack(spacing: 12) {
            banner
            if isPad, options.fourFingerGestures {
                RemoteTrackpadSystemButtons(isEnabled: store.canControl) { store.send(.systemGestureTapped($0)) }
            }
            surface
            hint(for: options)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if isPad, options.fourFingerGestures {
                Text("If iPadOS catches four- or five-finger swipes, turn off those gestures in Settings › Multitasking & Gestures.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, bottomInset + 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Trackpad")
    }

    /// Lists only the gestures that are currently on.
    private func hint(for options: RemoteTrackpadGestureOptions) -> Text {
        var parts = [String(localized: "Tap to click"), String(localized: "Two fingers to scroll or right-click")]
        if options.pinchToZoom { parts.append(String(localized: "Pinch to zoom")) }
        if options.threeFingerDrag { parts.append(String(localized: "Three fingers to drag")) }
        if options.fourFingerGestures {
            parts.append(String(localized: "Four fingers for Mission Control and Spaces"))
        }
        return Text(verbatim: parts.joined(separator: " · "))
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
                gestureOptions: store.gestureOptions,
                onGestures: { store.send(.gestures($0)) }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius).stroke(.primary.opacity(0.08), lineWidth: 1)
        }
        .opacity(store.canControl ? 1 : 0.5)
        .allowsHitTesting(store.canControl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .defersSystemGestures(on: .all)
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
