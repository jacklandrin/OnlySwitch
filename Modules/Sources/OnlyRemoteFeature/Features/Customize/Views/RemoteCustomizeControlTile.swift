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

    var body: some View {
        Button(action: action) {
            Group {
                if size == .small { compact } else { wide }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
                ControlTileIconView(icon: descriptor.icon, isShortcut: descriptor.id.kind == .shortcut, tint: isOn ? .white : .accentColor)
            } else {
                Image(systemName: "questionmark.square.dashed")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }

    private var compact: some View {
        VStack(alignment: .leading, spacing: 4) {
            icon
            Spacer(minLength: 0)
            Text(verbatim: title)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .foregroundStyle(isOn ? Color.white : Color.primary)
        }
    }

    private var wide: some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(isOn ? Color.white : Color.primary)
                if let presentation {
                    ControlTileStatusBadge(presentation: presentation, reduceMotion: reduceMotion)
                } else {
                    Text("Unavailable").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}
