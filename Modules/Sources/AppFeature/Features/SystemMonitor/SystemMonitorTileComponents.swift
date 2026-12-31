import SwiftUI

/// The one-line state of a reading that cannot be shown.
struct SystemMonitorUnavailableLine: View {
    var text = "Unavailable".localized()

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SystemMonitorUsageBar: View {
    let usage: Double
    let tint: Color

    private var fraction: Double { usage.isFinite ? min(max(usage, 0), 1) : 0 }

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(.primary.opacity(0.1))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * fraction)
                }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// A caption with its value; the value moves to a second line when both do not fit.
struct SystemMonitorValueRow: View {
    let title: String
    let value: String
    /// Decides whether one line is enough, so a changing value never moves the layout.
    let widest: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                Text(title)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Spacer(minLength: 4)
                SystemMonitorReservedText(text: value, widest: widest)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .foregroundStyle(.secondary)
                Text(value)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value))
    }
}

/// The small control that opens and closes a tile's details.
struct SystemMonitorDisclosureButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let isExpanded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isExpanded)
                    .foregroundStyle(.secondary)
                    .frame(width: 9)
                    .accessibilityHidden(true)
                Text(title)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .font(.caption)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(isExpanded ? "Expanded".localized() : "Collapsed".localized()))
    }
}
