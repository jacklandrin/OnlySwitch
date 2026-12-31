import ComposableArchitecture
import RemoteCore
import SwiftUI

struct RemoteMenuBarSpacingView: View {
    @Environment(\.remotePageBottomInset) private var bottomInset
    let store: StoreOf<RemoteMenuBarSpacingFeature>

    var body: some View {
        Group {
            if store.selectedMacID == nil {
                ContentUnavailableView(
                    "No Mac Selected",
                    systemImage: "desktopcomputer",
                    description: Text("Select a paired Mac from the navigation bar.")
                )
            } else if store.connectionState != .authenticated {
                ContentUnavailableView(
                    "Menu Bar Spacing",
                    systemImage: "wifi.slash",
                    description: Text("The selected Mac is offline.")
                )
            } else if let message = store.availabilityMessage {
                ContentUnavailableView(
                    "Menu Bar Spacing",
                    systemImage: "exclamationmark.triangle",
                    description: Text(verbatim: message)
                )
            } else if let snapshot = store.snapshot {
                ScrollView {
                    VStack(spacing: 16) {
                        if let commandError = store.commandError {
                            RemoteMenuBarSpacingWarning(text: Text(verbatim: commandError))
                        }
                        if snapshot.saveFailed {
                            RemoteMenuBarSpacingWarning(text: Text("Could not save the spacing. Try again."))
                        }
                        spacingCard
                        RemoteMenuBarSpacingAppsCard(store: store, snapshot: snapshot)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, bottomInset + 16)
                    .frame(maxWidth: 700)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Menu Bar Spacing")
        .sheet(isPresented: Binding(
            get: { store.isConfirming },
            set: { if $0 == false { store.send(.confirmationDismissed) } }
        )) {
            RemoteMenuBarSpacingApplySheet(store: store)
        }
    }

    private var spacingCard: some View {
        let spacing = store.state.spacing ?? RemoteMenuBarSpacingFeature.defaultSpacing
        return RemoteSystemMonitorCardSurface {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "arrow.left.and.right.square")
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Set the space between your Mac’s menu bar icons.")
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if store.isEntitled == false { RemotePlusBadge() }
                }
                RemoteMixerSlider(
                    label: String(localized: "Spacing"),
                    value: RemoteMenuBarSpacingFeature.sliderValue(for: spacing),
                    isEnabled: store.state.canChange,
                    minimumSymbol: "arrow.right.and.line.vertical.and.arrow.left",
                    maximumSymbol: "arrow.left.and.line.vertical.and.arrow.right",
                    onChange: { store.send(.spacingChanged(RemoteMenuBarSpacingFeature.spacing(forSliderValue: $0))) },
                    onEditingChanged: { if $0 == false { store.send(.spacingCommitted) } },
                    valueText: String(localized: "\(spacing) points"),
                    accessibilityStep: RemoteMenuBarSpacingFeature.sliderValue(for: 1)
                )
                Button {
                    store.send(.resetTapped)
                } label: {
                    Label("Reset to Default", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(store.state.canChange == false)
                Text("Applies to apps opened from now on. Running apps keep their old spacing until they are reopened.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct RemoteMenuBarSpacingWarning: View {
    let text: Text

    var body: some View {
        Label {
            text
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .font(.footnote)
        .foregroundStyle(.orange)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
