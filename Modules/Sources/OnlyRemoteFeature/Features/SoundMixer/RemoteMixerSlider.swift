import SwiftUI

struct RemoteMixerSlider: View {
    let label: String
    let value: Double
    var isEnabled = true
    var minimumSymbol: String?
    var maximumSymbol: String?
    let onChange: (Double) -> Void
    let onEditingChanged: (Bool) -> Void
    var onEdit: (() -> Void)?
    /// Shown and spoken instead of the percentage.
    var valueText: String? = nil
    var accessibilityStep: Double = 5
    /// `false` gives the label the whole width, where a narrow module cannot show both. VoiceOver keeps the value.
    var showsValue = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: label)
                    .font(.subheadline)
                    .lineLimit(2)
                    // Points need more room than a percentage; keep the name readable in a half-width module.
                    .minimumScaleFactor(valueText == nil && showsValue ? 1 : 0.7)
                Spacer(minLength: showsValue ? 8 : 0)
                if showsValue {
                    Text(verbatim: valueText ?? percentText)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityHidden(true)
            HStack(spacing: 8) {
                if let minimumSymbol { valueSymbol(minimumSymbol) }
                Slider(
                    value: Binding(get: { value }, set: onChange),
                    in: 0 ... 100,
                    onEditingChanged: onEditingChanged
                )
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityValue(Text(verbatim: valueText ?? percentText))
                .accessibilityAdjustableAction { direction in
                    let delta: Double
                    switch direction {
                    case .increment: delta = accessibilityStep
                    case .decrement: delta = -accessibilityStep
                    @unknown default: return
                    }
                    onChange(min(100, max(0, value + delta)))
                    onEditingChanged(false)
                }
                .accessibilityActions {
                    if let onEdit { Button("Edit", action: onEdit) }
                }
                if let maximumSymbol { valueSymbol(maximumSymbol) }
            }
        }
        .disabled(isEnabled == false)
    }

    private func valueSymbol(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private var percentText: String {
        (value / 100).formatted(.percent.precision(.fractionLength(0)))
    }
}
