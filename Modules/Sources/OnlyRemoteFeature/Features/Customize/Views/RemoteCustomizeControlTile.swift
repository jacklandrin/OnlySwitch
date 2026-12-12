import RemoteCore
import SwiftUI

/// A placed switch, button or player. It only reports the tap; the Controls tab decides what happens.
struct RemoteCustomizeControlTile: View {
    let title: String
    let descriptor: RemoteControlDescriptor?
    let presentation: ControlTilePresentation?
    let size: RemoteCustomizeModuleSize
    let isEnabled: Bool
    let action: () -> Void
    var onEdit: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cellHeight: CGFloat = 80

    var body: some View {
        Button(action: action) {
            Group {
                if size == .small { compact } else { wide }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cellHeight = $0 }
            .modifier(RemoteCustomizeModuleSurface(isHighlighted: isOn))
        }
        .buttonStyle(.plain)
        .disabled(isEnabled == false)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: presentation?.accessibilityValue ?? String(localized: "Unavailable")))
        .accessibilityActions {
            if let onEdit { Button("Edit", action: onEdit) }
        }
    }

    private var isOn: Bool { presentation?.visualState == .on }

    private var icon: some View {
        Group {
            if let descriptor {
                ControlTileIconView(icon: descriptor.icon, isShortcut: descriptor.id.kind == .shortcut,
                                    tint: isOn ? .white : .accentColor, side: nil)
            } else {
                Image(systemName: "questionmark.square.dashed")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: iconSide, height: iconSide)
        .accessibilityHidden(true)
    }

    /// Scales with the cell: 28 pt in an iPhone-sized cell, up to 40 pt in a large iPad cell.
    private var iconSide: CGFloat { min(max(cellHeight * 0.32, 28), 40) }

    private var compact: some View {
        VStack(alignment: .leading, spacing: 4) {
            icon
            Spacer(minLength: 0)
            if let pomodoro = presentation?.pomodoro {
                // A running Pomodoro shows its countdown in place of the title; the title stays the accessibility label.
                RemotePomodoroCountdownView(countdown: pomodoro, style: .compact, tint: isOn ? .white : .accentColor)
            } else {
                Text(verbatim: title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(isOn ? Color.white : Color.primary)
            }
        }
    }

    private var wide: some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(isOn ? Color.white : Color.primary)
                if let pomodoro = presentation?.pomodoro {
                    RemotePomodoroCountdownView(countdown: pomodoro, tint: isOn ? .white : .accentColor)
                } else if let presentation {
                    ControlTileStatusBadge(presentation: presentation, reduceMotion: reduceMotion)
                } else {
                    Text("Unavailable").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}
