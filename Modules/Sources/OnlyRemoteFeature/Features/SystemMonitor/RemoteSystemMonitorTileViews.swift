import RemoteCore
import SwiftUI

enum RemoteSystemMonitorTileMetrics {
    static let spacing: CGFloat = 10
    static let padding: CGFloat = 12
    static let contentSpacing: CGFloat = 6
    static let sparklineHeight: CGFloat = 30
    static let minimumControlSize: CGFloat = 44
}

/// Number formats shared by the tiles.
enum RemoteSystemMonitorFormat {
    static var unavailable: String { String(localized: "Unavailable") }
    /// What changing readings reserve room for.
    static var widestPercentage: String { percentage(1) }
    static var widestTemperature: String { temperature(100) }
    /// Just under 100 GB, more than any GPU uses.
    static var widestGPUMemory: String { memory(107_363_000_000) }

    static func percentage(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    static func temperature(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0)))) °C"
    }

    /// 1000-based, for disks and network traffic.
    static func bytes(_ value: Double) -> String {
        byteText(value, style: .file)
    }

    /// 1024-based like the Mac panel, for RAM and GPU memory.
    static func memory(_ value: UInt64) -> String {
        byteText(Double(value), style: .memory)
    }

    static func rate(_ value: Double) -> String {
        "\(bytes(value))/s"
    }

    private static func byteText(_ value: Double, style: ByteCountFormatter.CountStyle) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = style
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: Int64(min(max(value.isFinite ? value : 0, 0), 9e18)))
    }
}

extension View {
    /// The surface of one tile. It fills the offered height, so tiles in a row match.
    func remoteSystemMonitorTile() -> some View {
        RemoteSystemMonitorCardSurface(padding: RemoteSystemMonitorTileMetrics.padding) {
            frame(maxHeight: .infinity, alignment: .top)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Icon, title, an optional subtitle where it fits, and the current values.
struct RemoteSystemMonitorTileHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    let symbolName: String
    let tint: Color
    /// Longest first; the first that fits is shown, or none.
    var subtitles: [String] = []
    /// Everything the header says, including what does not fit.
    let accessibilityValue: String
    @ViewBuilder let trailing: Trailing

    @ScaledMetric(relativeTo: .subheadline) private var iconSize = 22.0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                label
                    .lineLimit(1)
                    .fixedSize()
                subtitle
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                values
                    .fixedSize()
                    .padding(.leading, 2)
            }
            VStack(alignment: .leading, spacing: 2) {
                label
                    .fixedSize(horizontal: false, vertical: true)
                values
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(minHeight: iconSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: accessibilityValue))
        .accessibilityAddTraits(.isHeader)
    }

    private var values: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            trailing
        }
    }

    private var label: some View {
        // Tight, so that "Memory 100 %" stays on one line in half of a 375 pt page.
        HStack(spacing: 4) {
            Image(systemName: symbolName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: iconSize, height: iconSize)
                .background(tint.opacity(0.15), in: .rect(cornerRadius: 6))
            Text(title)
                .font(.subheadline.weight(.semibold))
        }
    }

    private var subtitle: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(subtitles, id: \.self) { text in
                Text(verbatim: text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 8)
            }
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

/// Keeps room for the widest value, so a changing reading never moves the layout.
struct RemoteSystemMonitorReservedText: View {
    let text: String
    let widest: String

    var body: some View {
        Text(verbatim: widest)
            .hidden()
            .overlay(alignment: .trailing) {
                Text(verbatim: text).fixedSize()
            }
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }
}

/// The percentage in a tile header, or that there is none.
struct RemoteSystemMonitorHeaderPercentage: View {
    let usage: Double?

    var body: some View {
        if let usage {
            RemoteSystemMonitorReservedText(
                text: RemoteSystemMonitorFormat.percentage(usage),
                widest: RemoteSystemMonitorFormat.widestPercentage
            )
            .font(.headline)
        } else {
            Text("Unavailable")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// A title with its value; the value moves to a second line when both do not fit.
struct RemoteSystemMonitorValueRow: View {
    let title: LocalizedStringKey
    let value: String
    /// For readings that change: decides whether one line is enough and keeps the width stable.
    var widest: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(title)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Spacer(minLength: 6)
                RemoteSystemMonitorReservedText(text: value, widest: widest ?? value)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .foregroundStyle(.secondary)
                Text(verbatim: value)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(.footnote)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: value))
    }
}

struct RemoteSystemMonitorUnavailableLine: View {
    var body: some View {
        Text("Unavailable")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

struct RemoteSystemMonitorDisclosureButton: View {
    let title: LocalizedStringKey
    let isExpanded: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isExpanded)
                    .accessibilityHidden(true)
                Text(title)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .font(.footnote)
            .frame(minHeight: RemoteSystemMonitorTileMetrics.minimumControlSize)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The 44 pt hit area reaches into the spacing around it instead of adding to the tile.
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 0 : -8)
        .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
    }
}
