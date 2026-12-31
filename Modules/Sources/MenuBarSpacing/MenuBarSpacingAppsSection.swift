#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

/// What the running apps need: permission, pending apps, progress and the outcome of the last run.
struct MenuBarSpacingAppsSection: View {
    let store: StoreOf<MenuBarSpacingFeature>
    let compact: Bool
    let permissionHintKey: String?
    let appIcon: @MainActor (String) -> Image?
    let onApply: () -> Void

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 10) {
                if store.owners.status == .needsAccessibility {
                    permission
                } else {
                    status
                    if let report = store.report, report.isFinished { results(report) }
                    if store.owners.manualNames.isEmpty == false { manualApps }
                }
            }
            .padding(compact ? 12 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(MenuBarSpacingSurface())
        }
    }

    @ViewBuilder private var permission: some View {
        MenuBarSpacingNotice(
            key: "Finding apps with menu bar icons needs permission in System Settings.", symbol: "lock.shield"
        )
        if let permissionHintKey { MenuBarSpacingNotice(key: permissionHintKey, symbol: "info.circle") }
        Button("Open System Settings".localized()) { store.send(.openSettingsTapped) }
    }

    @ViewBuilder private var status: some View {
        if store.isApplying {
            let report = store.report
            let done = report?.results.count ?? 0
            let total = report?.total ?? 0
            Text(String(format: "Reopening apps: %lld of %lld".localized(), done, total))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            ProgressView(value: Double(done), total: Double(max(total, 1)))
                .accessibilityLabel(String(format: "Reopening apps: %lld of %lld".localized(), done, total))
        } else if store.owners.status == .notScanned {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity)
        } else {
            if store.owners.apps.isEmpty {
                MenuBarSpacingNotice(key: "No apps with menu bar icons found.", symbol: "menubar.rectangle")
            } else {
                pendingSummary
                Button("Apply Now".localized()) { onApply() }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.canApply == false)
            }
            if store.owners.status == .incomplete {
                MenuBarSpacingNotice(key: "Some apps did not answer. The list may be incomplete.")
            }
        }
    }

    private var pendingSummary: some View {
        let count = store.pendingApps.count
        return Label(
            count == 0
                ? "All listed apps use this spacing (estimated).".localized()
                : String(format: "%lld apps still use the old spacing (estimated).".localized(), count),
            systemImage: count == 0 ? "checkmark.circle.fill" : "clock.arrow.circlepath"
        )
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func results(_ report: MenuBarSpacingReport) -> some View {
        let rows = report.results
            .map { (id: $0.key, name: store.reportNames[$0.key] ?? "", result: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return VStack(alignment: .leading, spacing: 8) {
            Divider()
            ForEach(rows, id: \.id) { row in
                HStack(alignment: .top, spacing: 8) {
                    MenuBarSpacingAppIcon(image: appIcon(String(row.id.prefix { $0 != "|" })))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).font(.callout).lineLimit(1)
                        Label(title(row.result).localized(), systemImage: symbol(row.result))
                            .font(.caption)
                            .foregroundStyle(row.result == .reopened ? Color.secondary : Color.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        followUp(row.id, row.result)
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    @ViewBuilder private func followUp(_ id: String, _ result: MenuBarSpacingResult) -> some View {
        switch result {
        case .stillRunning:
            Text("If it quits within 10 minutes, OnlySwitch opens it again.".localized())
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .couldNotReopen:
            Button("Open".localized()) { store.send(.openTapped(id: id)) }
                .controlSize(.small)
        case .reopened, .skipped:
            EmptyView()
        }
    }

    private var manualApps: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            Text("Restart these yourself".localized()).font(.caption.bold())
            Text(store.owners.manualNames.formatted(.list(type: .and, width: .narrow)))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func title(_ result: MenuBarSpacingResult) -> String {
        switch result {
        case .reopened: "Reopened"
        case .stillRunning: "Still running"
        case .couldNotReopen: "Could not be reopened"
        case .skipped: "Skipped"
        }
    }

    private func symbol(_ result: MenuBarSpacingResult) -> String {
        switch result {
        case .reopened: "checkmark.circle"
        case .stillRunning: "hourglass"
        case .couldNotReopen: "xmark.octagon"
        case .skipped: "minus.circle"
        }
    }
}
#endif
