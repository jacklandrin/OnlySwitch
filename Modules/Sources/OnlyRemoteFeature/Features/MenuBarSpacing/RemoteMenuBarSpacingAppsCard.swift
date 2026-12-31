import ComposableArchitecture
import RemoteCore
import SwiftUI

/// Running apps: progress or what still uses the old spacing, and what must be done at the Mac.
struct RemoteMenuBarSpacingAppsCard: View {
    let store: StoreOf<RemoteMenuBarSpacingFeature>
    let snapshot: RemoteMenuBarSpacingSnapshot

    var body: some View {
        RemoteSystemMonitorCardSurface {
            VStack(alignment: .leading, spacing: 12) {
                if snapshot.isApplying {
                    progress
                } else if snapshot.appsStatus == .needsAccessibility {
                    Label {
                        Text("On your Mac, allow OnlySwitch to control apps in System Settings > Privacy & Security.")
                    } icon: {
                        Image(systemName: "lock.shield")
                    }
                    .font(.subheadline)
                } else {
                    summary
                    Button {
                        store.send(.applyTapped)
                    } label: {
                        Label("Apply Now", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(store.state.canChange == false)
                }
                if snapshot.problems.isEmpty == false {
                    Divider()
                    names("These apps were not reopened", snapshot.problems, symbol: "exclamationmark.triangle.fill", tint: .orange)
                }
                if snapshot.manualNames.isEmpty == false {
                    Divider()
                    names("Restart these yourself", snapshot.manualNames, symbol: "hand.raised", tint: .secondary)
                }
                if snapshot.ownAppIsPending {
                    note("Relaunch OnlySwitch on your Mac to update its own icons.")
                }
                note("System icons change after you log out and log in again.")
            }
        }
    }

    @ViewBuilder
    private var progress: some View {
        if snapshot.total > 0 {
            ProgressView(value: Double(snapshot.completed), total: Double(snapshot.total)) {
                Text("Reopening apps: \(snapshot.completed) of \(snapshot.total)")
                    .font(.subheadline)
            }
        } else {
            ProgressView {
                Text("Reopening apps…")
                    .font(.subheadline)
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var summary: some View {
        if snapshot.appsStatus == .complete || snapshot.appsStatus == .incomplete {
            let pending = snapshot.apps.count(where: \.isPending)
            Group {
                if pending > 0 {
                    Label("\(pending) apps still use the old spacing (estimated).", systemImage: "clock.arrow.circlepath")
                } else if snapshot.apps.isEmpty {
                    Label("No apps with menu bar icons found.", systemImage: "menubar.rectangle")
                } else {
                    Label("All listed apps use this spacing (estimated).", systemImage: "checkmark.circle")
                }
            }
            .font(.subheadline)
            if snapshot.appsStatus == .incomplete {
                RemoteMenuBarSpacingWarning(text: Text("Some apps did not answer. The list may be incomplete."))
            }
        }
    }

    private func names(_ title: LocalizedStringKey, _ names: [String], symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol).foregroundStyle(tint)
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
            Text(verbatim: names.formatted(.list(type: .and)))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}
