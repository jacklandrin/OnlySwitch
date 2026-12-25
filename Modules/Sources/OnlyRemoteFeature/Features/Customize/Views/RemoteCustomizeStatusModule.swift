import RemoteCore
import SwiftUI

/// A placed System Status metric. Read-only: the root streams System Monitor while it is placed.
struct RemoteCustomizeStatusModule: View {
    let presentation: RemoteCustomizeStatusPresentation
    let size: RemoteCustomizeModuleSize
    var onEdit: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if size == .small {
                StatusCompactContent(presentation: presentation, tint: tint)
            } else {
                StatusWideContent(presentation: presentation, tint: tint)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(RemoteCustomizeModuleSurface())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: presentation.title))
        .accessibilityValue(Text(verbatim: presentation.accessibilityValue))
        .accessibilityActions {
            if let onEdit { Button("Edit", action: onEdit) }
        }
    }

    /// Same per-metric colors as OnlyControl; red when nearly saturated.
    private var tint: Color {
        if presentation.isCritical { return .red }
        switch presentation.metric {
        case .gpu: return .purple
        case .cpu: return colorScheme == .dark ? Color(red: 0.20, green: 0.68, blue: 1) : .accentColor
        case .memory: return .mint
        case .disk: return .orange
        case .network: return .blue
        case .battery: return .green
        }
    }
}

private struct StatusCompactContent: View {
    let presentation: RemoteCustomizeStatusPresentation
    let tint: Color

    var body: some View {
        VStack(spacing: 2) {
            switch presentation.content {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unavailable:
                Text("Unavailable")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .usage(fraction, _):
                RemoteCustomizeUsageRing(fraction: fraction, valueText: presentation.ringText ?? "", tint: tint)
            case let .network(download, upload):
                StatusNetworkRates(download: download, upload: upload, font: .caption2.monospacedDigit())
                    .frame(maxHeight: .infinity)
            }
            HStack(spacing: 2) {
                if presentation.isCharging {
                    Image(systemName: "bolt.fill").font(.caption2)
                }
                Text(verbatim: presentation.title)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}

private struct StatusWideContent: View {
    let presentation: RemoteCustomizeStatusPresentation
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            if case let .usage(fraction, _) = presentation.content {
                RemoteCustomizeUsageRing(fraction: fraction, valueText: presentation.ringText ?? "", tint: tint)
                    .frame(maxWidth: 64)
            }
            VStack(alignment: .leading, spacing: 2) {
                Label {
                    Text(verbatim: presentation.title).lineLimit(1)
                } icon: {
                    Image(systemName: presentation.symbol).accessibilityHidden(true)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                switch presentation.content {
                case .loading:
                    ProgressView().controlSize(.small)
                case let .unavailable(message):
                    Text(verbatim: message ?? String(localized: "Unavailable"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                case let .usage(_, detail):
                    Text(verbatim: presentation.percentText ?? "")
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(presentation.isCritical ? Color.red : Color.primary)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                case let .network(download, upload):
                    StatusNetworkRates(download: download, upload: upload, font: .caption.monospacedDigit())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct StatusNetworkRates: View {
    let download: String
    let upload: String
    let font: Font

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label { Text(verbatim: download) } icon: { Image(systemName: "arrow.down").accessibilityHidden(true) }
            Label { Text(verbatim: upload) } icon: { Image(systemName: "arrow.up").accessibilityHidden(true) }
        }
        .font(font)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

#Preview {
    VStack(spacing: 12) {
        HStack(spacing: 12) {
            RemoteCustomizeStatusModule(presentation: .init(metric: .cpu, content: .usage(fraction: 0.42, detail: "54 °C")), size: .small)
            RemoteCustomizeStatusModule(presentation: .init(metric: .network, content: .network(download: "1.5 MB/s", upload: "20 KB/s")), size: .small)
        }
        .frame(height: 84)
        RemoteCustomizeStatusModule(presentation: .init(metric: .memory, content: .usage(fraction: 0.93, detail: "15 GB / 16 GB")), size: .wide)
            .frame(height: 84)
        RemoteCustomizeStatusModule(presentation: .init(metric: .gpu, content: .unavailable(message: "This Mac needs a newer OnlySwitch version to share System Monitor.")), size: .wide)
            .frame(height: 84)
    }
    .padding()
}
