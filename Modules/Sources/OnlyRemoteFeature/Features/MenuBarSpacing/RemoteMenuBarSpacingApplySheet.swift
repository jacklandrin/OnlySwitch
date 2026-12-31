import ComposableArchitecture
import RemoteCore
import SwiftUI

/// The apps to quit and reopen. Only what is shown and ticked here is sent.
struct RemoteMenuBarSpacingApplySheet: View {
    let store: StoreOf<RemoteMenuBarSpacingFeature>

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Quit and reopen these apps?")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("OnlySwitch asks each app to quit and opens it again. Apps with unsaved changes may ask you first.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                if store.snapshot?.saveFailed == true {
                    Section {
                        RemoteMenuBarSpacingWarning(text: Text("Could not save the spacing. Try again."))
                    }
                }
                Section {
                    apps
                } footer: {
                    if store.appList == .current, store.snapshot?.appsStatus == .incomplete {
                        Text("Some apps did not answer. The list may be incomplete.")
                    }
                }
            }
            .listSectionSpacing(.compact)
            .navigationTitle("Apply Now")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { store.send(.confirmationDismissed) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    store.send(.applyConfirmed)
                } label: {
                    Text("Quit and Reopen")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(store.state.canConfirm == false)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var apps: some View {
        if store.state.awaitsAppList || store.snapshot?.isUpdatingApps == true && store.appList == .current {
            ProgressView {
                Text("Looking for apps…")
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        } else if store.appList != .current {
            VStack(spacing: 12) {
                Text("Your Mac did not answer in time.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Try Again") { store.send(.appListRetryTapped) }
                    .buttonStyle(.bordered)
                    .disabled(store.state.canChange == false)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        } else if store.state.apps.isEmpty {
            Text("No apps with menu bar icons found.")
                .foregroundStyle(.secondary)
        } else {
            ForEach(store.state.apps) { app in
                Toggle(isOn: Binding(
                    get: { store.selection.contains(app.id) },
                    set: { _ in store.send(.selectionToggled(app.id)) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: app.name)
                        if app.hasDockIcon {
                            Text("Has a Dock icon. Save your work first.")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        } else if app.needsCare {
                            // Not a `Label`: in a list row its icon takes a line of its own.
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .accessibilityHidden(true)
                                Text("Quitting this app can interrupt you. Select it only if you are sure.")
                            }
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        }
                        if app.isPending == false {
                            Text("Already uses this spacing")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(minHeight: 44)
            }
        }
    }
}
