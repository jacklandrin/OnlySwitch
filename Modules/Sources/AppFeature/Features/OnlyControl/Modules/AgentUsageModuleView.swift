import ComposableArchitecture
import Extensions
import OnlyAgent
import OnlyControl
import SwiftUI

/// Cached Claude or Codex usage. It never starts a refresh, which could show a Keychain prompt.
struct AgentUsageModuleView: View {
    let agent: OnlyControlAgent
    let size: OnlyControlModuleSize
    let entry: OnlyControlCatalogEntry
    let store: StoreOf<OnlyControlReducer>
    let onShowDetails: () -> Void

    private var windows: (session: AgentUsageWindow?, weekly: AgentUsageWindow?, hasFailure: Bool) {
        switch agent {
        case .claude:
            let snapshot = store.claudeUsage.snapshot
            return (
                snapshot?.session.map { .init(percent: $0.remainingPercent, resetAt: $0.resetAt) },
                snapshot?.weekly.map { .init(percent: $0.remainingPercent, resetAt: $0.resetAt) },
                store.claudeUsage.failure != nil
            )
        case .codex:
            let snapshot = store.codexUsage.snapshot
            return (
                snapshot?.session.map { .init(percent: $0.remainingPercent, resetAt: $0.resetAt) },
                snapshot?.weekly.map { .init(percent: $0.remainingPercent, resetAt: $0.resetAt) },
                store.codexUsage.failureMessage != nil
            )
        }
    }

    var body: some View {
        WithPerceptionTracking {
            let windows = windows
            OnlyControlModuleSurface(title: entry.title) {
                if size == .small {
                    smallContent(windows.session)
                } else {
                    OnlyControlModuleHeader(entry: entry, onShowDetails: onShowDetails)
                    Spacer(minLength: 0)
                    if windows.session == nil, windows.weekly == nil {
                        Label("Unavailable".localized(), systemImage: windows.hasFailure ? "exclamationmark.triangle" : "ellipsis")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        AgentUsageBar(title: "Session (5-hour)".localized(), window: windows.session, showsReset: size == .large)
                        AgentUsageBar(title: "Weekly".localized(), window: windows.weekly, showsReset: size == .large)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func smallContent(_ session: AgentUsageWindow?) -> some View {
        Button(action: onShowDetails) {
            VStack(spacing: 2) {
                Gauge(value: Double(session?.percent ?? 0), in: 0...100) {
                    Text(entry.title)
                } currentValueLabel: {
                    Text(session.map { "\($0.percent)" } ?? "–")
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(.accentColor)
                .scaleEffect(0.9)
                HStack(spacing: 4) {
                    OnlyControlEntryIcon(entry: entry)
                        .frame(width: 12, height: 12)
                    Text(entry.title).font(.caption2).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .help("Show Details".localized())
    }
}

struct AgentUsageWindow: Equatable {
    let percent: Int
    let resetAt: Date?
}

private struct AgentUsageBar: View {
    let title: String
    let window: AgentUsageWindow?
    let showsReset: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let window {
                Text("%@ %@%% left".localizeWithFormat(arguments: title, window.percent.formatted()))
                    .font(.caption2)
                    .lineLimit(1)
                ProgressView(value: Double(window.percent), total: 100)
                    .progressViewStyle(.linear)
                    .tint(window.percent < 20 ? .red : .accentColor)
                if showsReset, let resetAt = window.resetAt {
                    Text(resetAt, style: .relative).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
