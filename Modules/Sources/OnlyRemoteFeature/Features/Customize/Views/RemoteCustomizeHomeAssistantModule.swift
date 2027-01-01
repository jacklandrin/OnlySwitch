import RemoteCore
import SwiftUI

/// A placed Home Assistant device. Taps and the slider go to the Home Assistant tab, which gates them on Plus.
struct RemoteCustomizeHomeAssistantModule: View {
    let tile: RemoteHomeAssistantTile
    let size: RemoteCustomizeModuleSize
    let showsPlusBadge: Bool
    let onAction: (RemoteHomeAssistantCommand.Action) -> Void
    let onBrightnessChange: (Double) -> Void
    let onBrightnessCommit: () -> Void
    var onEdit: (() -> Void)?

    @State private var cellHeight: CGFloat = 80

    var body: some View {
        RemoteCustomizeGlassBoundary {
            if size != .small, let percent = tile.percent {
                slider(percent: percent)
            } else if let tap = tile.tap {
                Button { onAction(tap) } label: { card }
                    .buttonStyle(.plain)
                    .modifier(accessibility)
            } else {
                card
                    .accessibilityElement(children: .ignore)
                    .modifier(accessibility)
            }
        }
        .overlay(alignment: .topTrailing) {
            if showsPlusBadge { RemotePlusBadge().offset(x: 4, y: -8) }
        }
    }

    private var accessibility: ModuleAccessibility {
        ModuleAccessibility(
            name: tile.name,
            value: [tile.noticeKey.map(localized) ?? tile.state?.localized, tile.isSending ? localized("Sending command") : nil]
                .compactMap { $0 }.joined(separator: ", "),
            isToggle: tile.isOn != nil && tile.tap != nil,
            onEdit: onEdit
        )
    }

    private var card: some View {
        Group {
            if size == .small { compact } else { wide }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cellHeight = $0 }
        .modifier(RemoteCustomizeModuleSurface(isHighlighted: tile.isActive))
    }

    private var compact: some View {
        VStack(alignment: .leading, spacing: tile.noticeKey == nil ? 2 : 0) {
            HStack(alignment: .top) {
                icon
                Spacer(minLength: 0)
                if isBusy { ProgressView().controlSize(.small).tint(primary) }
            }
            Spacer(minLength: 0)
            name.lineLimit(detail == nil ? 2 : 1)
            detailText.lineLimit(tile.noticeKey == nil ? 1 : 3)
        }
    }

    private var wide: some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                name.lineLimit(2)
                detailText.lineLimit(2)
            }
            Spacer(minLength: 0)
            if isBusy { ProgressView().controlSize(.small).tint(primary) }
        }
        .frame(maxHeight: .infinity)
    }

    private func slider(percent: Int) -> some View {
        HStack(spacing: 8) {
            if tile.isSending {
                ProgressView()
                    .frame(width: 44, height: 44)
                    .accessibilityLabel(Text("Sending command"))
            } else {
                RemoteHomeAssistantPowerButton(isOn: tile.isOn == true, isEnabled: tile.isEnabled) {
                    if let tap = tile.tap { onAction(tap) }
                }
                .accessibilityLabel(Text(verbatim: tile.name))
                .accessibilityValue(Text(verbatim: tile.state?.localized ?? ""))
                .accessibilityActions {
                    if let onEdit { Button("Edit", action: onEdit) }
                }
            }
            RemoteMixerSlider(
                // A failed command says so in place of the name, which the module still has for VoiceOver.
                label: tile.noticeKey.map(localized) ?? tile.name,
                value: Double(percent),
                isEnabled: tile.isEnabled,
                onChange: onBrightnessChange,
                onEditingChanged: { if $0 == false { onBrightnessCommit() } },
                onEdit: onEdit,
                showsValue: size != .wide
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(RemoteCustomizeModuleSurface())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: tile.name))
    }

    private var isBusy: Bool { tile.isSending || tile.status == .loading }

    /// Accent surfaces need white text; on the neutral ones the system colors adapt to light and dark.
    private var primary: Color {
        if tile.isActive { return .white }
        return tile.isDimmed ? .secondary : .primary
    }

    private var icon: some View {
        Image(systemName: tile.symbol)
            .resizable()
            .scaledToFit()
            .frame(width: iconSide, height: iconSide)
            .foregroundStyle(tile.isActive ? Color.white : tile.isDimmed ? Color.secondary : Color.accentColor)
            .accessibilityHidden(true)
    }

    /// Scales with the cell, and leaves room for two lines below it in the smallest one.
    /// A notice in the smallest module is longer than a state, so its icon makes room for it.
    private var iconSide: CGFloat {
        if size == .small, tile.noticeKey != nil { return 16 }
        return min(max(cellHeight * 0.28, 20), 40)
    }

    private var name: some View {
        Text(verbatim: tile.name)
            .font(.caption.weight(.semibold))
            .minimumScaleFactor(0.75)
            .foregroundStyle(primary)
    }

    private var detail: String? { tile.noticeKey.map(localized) ?? tile.state?.localized }

    @ViewBuilder
    private var detailText: some View {
        if let detail {
            Text(verbatim: detail)
                .font(.caption2.monospacedDigit())
                .minimumScaleFactor(0.7)
                .foregroundStyle(tile.isActive ? Color.white : Color.secondary)
        }
    }

    private func localized(_ key: String) -> String {
        RemoteHomeAssistantText.key(key).localized
    }
}

private struct ModuleAccessibility: ViewModifier {
    let name: String
    let value: String
    let isToggle: Bool
    let onEdit: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(Text(verbatim: name))
            .accessibilityValue(Text(verbatim: value))
            .accessibilityAddTraits(isToggle ? .isToggle : [])
            .accessibilityActions {
                if let onEdit { Button("Edit", action: onEdit) }
            }
    }
}
