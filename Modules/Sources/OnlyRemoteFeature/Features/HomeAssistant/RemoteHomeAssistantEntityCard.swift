import RemoteCore
import SwiftUI

/// One device of the tab: its state, its control and, for a dimmable light, its slider.
struct RemoteHomeAssistantEntityCard: View {
    let tile: RemoteHomeAssistantTile
    let control: RemoteHomeAssistantEntity.Control
    let onAction: (RemoteHomeAssistantCommand.Action) -> Void
    let onBrightnessChange: (Double) -> Void
    let onBrightnessCommit: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        RemoteSystemMonitorCardSurface(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                header
                if let percent = tile.percent {
                    RemoteMixerSlider(
                        label: String(localized: "Brightness"),
                        value: Double(percent),
                        isEnabled: tile.isEnabled,
                        onChange: onBrightnessChange,
                        onEditingChanged: { if $0 == false { onBrightnessCommit() } }
                    )
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: tile.name))
    }

    private var header: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            HStack(spacing: 12) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: tile.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tile.isDimmed ? Color.secondary : Color.primary)
                    if control != .readOnly, let state = tile.state {
                        Text(verbatim: state.localized)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let notice = tile.noticeKey {
                        Label(LocalizedStringKey(notice), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            trailing
        }
    }

    private var icon: some View {
        Image(systemName: tile.symbol)
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(tile.isActive ? Color.white : Color.primary)
            .frame(width: 40, height: 40)
            .background(tile.isActive ? Color.accentColor : Color.secondary.opacity(0.16), in: .circle)
            .opacity(tile.isDimmed ? 0.5 : 1)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var trailing: some View {
        if tile.isSending {
            ProgressView()
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(Text("Sending command"))
        } else {
            switch control {
            case .toggle, .dimmableLight:
                RemoteHomeAssistantPowerButton(isOn: tile.isOn == true, isEnabled: tile.isEnabled) {
                    if let tap = tile.tap { onAction(tap) }
                }
                .accessibilityLabel(Text(verbatim: tile.name))
                .accessibilityValue(Text(verbatim: tile.state?.localized ?? ""))
            case .run:
                commandButton("Run", action: .run)
            case .press:
                commandButton("Press", action: .press)
            case .readOnly:
                if let state = tile.state {
                    Text(verbatim: state.localized)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(tile.isDimmed ? Color.secondary : Color.primary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
    }

    private func commandButton(_ title: String.LocalizationValue, action: RemoteHomeAssistantCommand.Action) -> some View {
        let text = String(localized: title)
        return Button {
            onAction(action)
        } label: {
            Text(verbatim: text)
                .frame(minWidth: 44, minHeight: 30)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .frame(minHeight: 44)
        .disabled(tile.isEnabled == false)
        .accessibilityLabel(Text(verbatim: "\(text), \(tile.name)"))
    }
}

/// A round button that is filled while the device is on. It shows the reported state, not the wish.
struct RemoteHomeAssistantPowerButton: View {
    let isOn: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "power")
                .font(.body.bold())
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .frame(width: 44, height: 44)
                .background(isOn ? Color.accentColor : Color.secondary.opacity(0.16), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .disabled(isEnabled == false)
        .accessibilityAddTraits(.isToggle)
    }
}
