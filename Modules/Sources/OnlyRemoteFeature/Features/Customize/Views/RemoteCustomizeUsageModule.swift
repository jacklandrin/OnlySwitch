import SwiftUI

/// A placed Codex or Claude Usage module. Tapping it refreshes that agent through its own tab.
struct RemoteCustomizeUsageModule: View {
    let presentation: RemoteCustomizeUsagePresentation
    let size: RemoteCustomizeModuleSize
    var isEditing = false
    let onRefresh: () -> Void
    var onEdit: (() -> Void)?

    var body: some View {
        Button(action: onRefresh) {
            Group {
                if size == .small {
                    UsageCompactContent(presentation: presentation)
                } else {
                    // A wide cell is one row tall; drop the header when the text is too large to fit.
                    ViewThatFits(in: .vertical) {
                        UsageWideContent(presentation: presentation, showsHeader: true)
                        UsageWideContent(presentation: presentation, showsHeader: false)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(RemoteCustomizeModuleSurface())
            .overlay(alignment: .topTrailing) {
                UsageUpdateIndicator(presentation: presentation).padding(6)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: presentation.title))
        .accessibilityValue(Text(verbatim: presentation.accessibilityValue))
        .modifier(UsageRefreshAccessibility(isEditing: isEditing))
        .accessibilityActions {
            if let onEdit { Button("Edit", action: onEdit) }
        }
    }
}

/// Offers the refresh hint and button trait only while tapping refreshes.
private struct UsageRefreshAccessibility: ViewModifier {
    let isEditing: Bool

    func body(content: Content) -> some View {
        if let hint = RemoteCustomizeUsagePresentation.accessibilityHint(isEditing: isEditing) {
            content.accessibilityHint(Text(verbatim: hint))
        } else {
            content.accessibilityRemoveTraits(.isButton)
        }
    }
}

/// The agent's template logo, as on its tab.
struct RemoteCustomizeAgentLogo: View {
    let agent: RemoteCustomizeAgent
    let side: CGFloat

    var body: some View {
        Image(agent.imageName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

private struct UsageCompactContent: View {
    let presentation: RemoteCustomizeUsagePresentation
    @ScaledMetric(relativeTo: .caption2) private var logoSide = 12.0

    var body: some View {
        VStack(spacing: 2) {
            switch presentation.status {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .failed(title):
                Text(verbatim: title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready:
                RemoteCustomizeUsageRing(
                    fraction: presentation.session?.fraction,
                    valueText: presentation.session.map { $0.remainingPercent.formatted() } ?? "–",
                    tint: presentation.session?.isLow == true ? .red : .accentColor
                )
            }
            HStack(spacing: 4) {
                RemoteCustomizeAgentLogo(agent: presentation.agent, side: logoSide)
                Text(verbatim: presentation.title).font(.caption2).lineLimit(1)
            }
        }
    }
}

private struct UsageWideContent: View {
    let presentation: RemoteCustomizeUsagePresentation
    let showsHeader: Bool
    @ScaledMetric(relativeTo: .caption) private var logoSide = 16.0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsHeader {
                HStack(spacing: 6) {
                    RemoteCustomizeAgentLogo(agent: presentation.agent, side: logoSide)
                    Text(verbatim: presentation.title).font(.caption.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            switch presentation.status {
            case .loading:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
            case let .failed(title):
                Text(verbatim: title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            case .ready:
                HStack(alignment: .top, spacing: 12) {
                    UsageWindowBar(title: String(localized: "Session (5-hour)"), window: presentation.session)
                    UsageWindowBar(title: String(localized: "Weekly"), window: presentation.weekly)
                }
            }
        }
    }
}

/// Independent of the header so compact cells and large text retain refresh/failure feedback.
private struct UsageUpdateIndicator: View {
    let presentation: RemoteCustomizeUsagePresentation

    var body: some View {
        Group {
            if presentation.isRefreshing {
                ProgressView().controlSize(.mini)
            } else if presentation.isStale {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Percentage, a thin bar, then the window name (OnlyControl's compact bar, without GeometryReader).
private struct UsageWindowBar: View {
    let title: String
    let window: RemoteCustomizeUsagePresentation.Window?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: window.map { $0.fraction.formatted(.percent.precision(.fractionLength(0))) } ?? "–")
                .font(.callout.bold().monospacedDigit())
                .foregroundStyle(window?.isLow == true ? Color.red : Color.primary)
                .lineLimit(1)
            ProgressView(value: window?.fraction ?? 0)
                .progressViewStyle(.linear)
                .tint(window?.isLow == true ? .red : .accentColor)
            Text(verbatim: title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    VStack(spacing: 12) {
        HStack(spacing: 12) {
            RemoteCustomizeUsageModule(presentation: .init(agent: .codex, session: .init(remainingPercent: 73, resetAt: nil), weekly: .init(remainingPercent: 40, resetAt: nil), status: .ready, isStale: false), size: .small, onRefresh: {})
            RemoteCustomizeUsageModule(presentation: .init(agent: .claude, session: nil, weekly: nil, status: .loading, isStale: false), size: .small, onRefresh: {})
        }
        .frame(height: 84)
        RemoteCustomizeUsageModule(presentation: .init(agent: .claude, session: .init(remainingPercent: 12, resetAt: nil), weekly: .init(remainingPercent: 64, resetAt: nil), status: .ready, isStale: true), size: .wide, onRefresh: {})
            .frame(height: 84)
        RemoteCustomizeUsageModule(presentation: .init(agent: .codex, session: nil, weekly: nil, status: .failed(title: "Update OnlySwitch"), isStale: false), size: .wide, onRefresh: {})
            .frame(height: 84)
    }
    .padding()
}
