import ComposableArchitecture
import SwiftUI

/// Turns the optional trackpad gestures on or off. Without OnlyRemote Plus they show off,
/// and turning one on opens the Plus page.
struct RemoteTrackpadSettingsView: View {
    let store: StoreOf<RemoteTrackpadFeature>
    let plusAccessStore: StoreOf<RemotePlusAccessFeature>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let options = store.gestureOptions
        Form {
            Section {
                toggle(
                    "Two-Finger Pinch to Zoom",
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    isOn: Binding(get: { options.pinchToZoom }, set: { store.send(.pinchToZoomToggled($0)) })
                )
                toggle(
                    "Three-Finger Drag",
                    systemImage: "hand.draw",
                    isOn: Binding(get: { options.threeFingerDrag }, set: { store.send(.threeFingerDragToggled($0)) })
                )
                toggle(
                    "Four-Finger Gestures",
                    systemImage: "rectangle.3.group",
                    isOn: Binding(
                        get: { options.fourFingerGestures },
                        set: { store.send(.fourFingerGesturesToggled($0)) }
                    )
                )
            } footer: {
                Text("Four-finger swipes and the iPad buttons open Mission Control, App Exposé and Spaces.")
            }

            if store.isEntitled == false {
                Section {
                    Button("View OnlyRemote Plus", systemImage: "sparkles") {
                        store.send(.paywallPresentationChanged(true))
                    }
                } footer: {
                    Text("Requires OnlyRemote Plus")
                }
            }
        }
        .navigationDestination(isPresented: paywallPresented) {
            RemotePaywallView(
                store: plusAccessStore.scope(state: \.paywall, action: \.paywall),
                presentation: .inline,
                feature: .trackpadGestures
            )
        }
        .navigationTitle("Trackpad Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }

    private func toggle(
        _ title: LocalizedStringKey,
        systemImage: String,
        isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 8) {
                Label(title, systemImage: systemImage)
                RemotePlusBadge()
            }
        }
    }

    private var paywallPresented: Binding<Bool> {
        Binding(
            get: { store.isPaywallPresented },
            set: { store.send(.paywallPresentationChanged($0)) }
        )
    }
}
