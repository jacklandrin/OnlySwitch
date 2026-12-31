import SwiftUI
import SystemMonitor

/// Icon, title, an optional subtitle where it fits, and the current values.
struct SystemMonitorTileHeader<Trailing: View>: View {
    let title: String
    let symbolName: String
    let tint: Color
    /// Longest first; the first that fits is shown, or none.
    var subtitles: [String] = []
    /// Everything the header says, including what does not fit.
    let accessibilityValue: String
    var details: String = ""
    @ViewBuilder let trailing: Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                label
                    .lineLimit(1)
                    .fixedSize()
                subtitle
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                values
                    .padding(.leading, 4)
            }
            VStack(alignment: .leading, spacing: 2) {
                label
                    .fixedSize(horizontal: false, vertical: true)
                values
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(minHeight: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(accessibilityValue))
        .accessibilityAddTraits(.isHeader)
        .help(details)
        // The tooltip would otherwise be read as a hint, repeating the value.
        .accessibilityHint(Text(verbatim: ""))
    }

    private var values: some View {
        HStack(spacing: 4) {
            trailing
        }
    }

    private var label: some View {
        HStack(spacing: 4) {
            Image(systemName: symbolName)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 17, height: 17)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            Text(title)
                .font(.subheadline.weight(.semibold))
        }
    }

    private var subtitle: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(subtitles, id: \.self) { text in
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 6)
            }
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

/// Keeps room for the widest value, so a changing reading never moves the layout.
struct SystemMonitorReservedText: View {
    let text: String
    let widest: String

    var body: some View {
        Text(widest)
            .hidden()
            .overlay(alignment: .trailing) {
                Text(text).fixedSize()
            }
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }
}

/// The short temperature, when there is one, and the percentage.
struct SystemMonitorHeaderValues: View {
    var temperature: Double?
    let usage: Double?

    var body: some View {
        if let temperature {
            SystemMonitorReservedText(
                text: SystemMonitorTemperaturePresentation.short(temperature),
                widest: SystemMonitorTemperaturePresentation.short(100)
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        if let usage {
            SystemMonitorReservedText(
                text: SystemMonitorFormatter.percentage(usage),
                widest: SystemMonitorFormatter.percentage(1)
            )
            .font(.headline)
        }
    }
}
