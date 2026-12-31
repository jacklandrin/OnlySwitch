import SwiftUI

/// A placed volume, brightness or spacing slider. Changes go to the owning tab, which gates them on Plus.
struct RemoteCustomizeSliderModule: View {
    let presentation: RemoteCustomizeSliderPresentation
    let showsPlusBadge: Bool
    let onChange: (Double) -> Void
    let onCommit: () -> Void
    var onToggleMute: (() -> Void)?
    var onEdit: (() -> Void)?
    var accessibilityStep: Double = 5

    var body: some View {
        // Resolve card glass before drawing the Plus overlay, even inside the grid's glass container.
        RemoteCustomizeGlassBoundary {
            HStack(spacing: 8) {
                if presentation.status == .ready || presentation.status == .loading {
                    RemoteMixerSlider(
                        label: presentation.title,
                        value: presentation.value,
                        isEnabled: presentation.isEnabled,
                        onChange: onChange,
                        onEditingChanged: { if $0 == false { onCommit() } },
                        onEdit: onEdit,
                        valueText: presentation.valueText,
                        accessibilityStep: accessibilityStep
                    )
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Label { Text(verbatim: presentation.title).lineLimit(1) } icon: { Image(systemName: presentation.symbol) }
                            .font(.subheadline)
                        Text(statusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityActions {
                        if let onEdit { Button("Edit", action: onEdit) }
                    }
                }
                if let onToggleMute, let isMuted = presentation.isMuted {
                    Button(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", action: onToggleMute)
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .disabled(presentation.isEnabled == false)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(RemoteCustomizeModuleSurface())
        }
        .overlay(alignment: .topTrailing) {
            if showsPlusBadge { RemotePlusBadge().offset(x: 4, y: -8) }
        }
        .accessibilityElement(children: .contain)
    }

    private var statusText: LocalizedStringKey {
        switch presentation.status {
        case .notRunning: "Not Running"
        case .disconnected: "Disconnected"
        case .ready, .loading, .unavailable: "Unavailable"
        }
    }
}
