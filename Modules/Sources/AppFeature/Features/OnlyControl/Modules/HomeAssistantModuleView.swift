import ComposableArchitecture
import Extensions
import HomeAssistant
import OnlyControl
import SwiftUI

/// One Home Assistant entity. The host of the session is started by the reducer, not this view.
struct HomeAssistantModuleView: View {
    let store: StoreOf<HomeAssistantFeature>
    let id: HomeAssistantEntityID
    let size: OnlyControlModuleSize
    /// Edit mode covers the module for the pointer only. VoiceOver still reaches its controls, which would
    /// switch a real device.
    let isEditing: () -> Bool
    let onShowDetails: () -> Void

    var body: some View {
        WithPerceptionTracking {
            // Home Assistant reports states up to four times per second. The tile is redrawn only if it differs.
            HomeAssistantTileView(
                tile: store.state.tile(for: id),
                size: size,
                onTap: tap,
                onBrightnessChanged: change,
                onBrightnessCommitted: commit
            )
            .equatable()
        }
    }

    /// Reads the state at the click, not the one that was drawn.
    private func tap() {
        guard !isEditing() else { return }
        switch store.state.tile(for: id).tap {
        case let .perform(action): store.send(.actionTapped(id, action))
        case .openTab: onShowDetails()
        case .none: break
        }
    }

    private func change(_ percent: Double) {
        guard !isEditing() else { return }
        store.send(.brightnessChanged(id, percent))
    }

    private func commit(_ percent: Double) {
        guard !isEditing() else { return }
        // A drag has already reported its value; a VoiceOver step arrives only here.
        if Int(percent.rounded()) != store.state.brightnessPercent(of: id) {
            store.send(.brightnessChanged(id, percent))
        }
        store.send(.brightnessCommitted(id))
    }
}

/// Draws a `HomeAssistantTile`. A dimmable light that is wide or full width has a slider below its header.
struct HomeAssistantTileView: View, Equatable {
    let tile: HomeAssistantTile
    let size: OnlyControlModuleSize
    let onTap: () -> Void
    let onBrightnessChanged: (Double) -> Void
    let onBrightnessCommitted: (Double) -> Void

    /// The closures of a module always do the same.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tile == rhs.tile && lhs.size == rhs.size
    }

    var body: some View {
        if size != .small, let percent = tile.percent {
            VStack(spacing: 4) {
                button { row(isHeader: true) }
                slider(percent)
            }
            .padding(10)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .clipped()
            .onlyControlModuleBackground()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(tile.name)
        } else {
            button {
                Group {
                    if size == .small {
                        column
                    } else {
                        row(isHeader: false)
                    }
                }
                .padding(size == .small ? 6 : 12)
                .foregroundStyle(tile.isActive ? .white : .primary)
            }
            .clipped()
            .onlyControlModuleBackground(isActive: tile.isActive)
        }
    }

    private func button(@ViewBuilder label: () -> some View) -> some View {
        Button(action: onTap) {
            label()
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .help(([tile.name] + [detail].compactMap { $0 }).joined(separator: "\n"))
        .accessibilityLabel(tile.name)
        .accessibilityValue(spokenValue)
        .accessibilityHint(tile.tap == .openTab ? "Show Details".localized() : "")
        .accessibilityAddTraits(tile.isActive ? .isSelected : [])
        .accessibilityRemoveTraits(tile.tap == .none ? .isButton : [])
    }

    /// The state in words, or why there is none.
    private var detail: String? {
        tile.noticeKey?.localized() ?? tile.stateText
    }

    private var spokenValue: String {
        [detail, tile.isSending ? "Sending command".localized() : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// White only on a tile in the accent colour. Above the slider the tile stays neutral.
    private func secondaryStyle(isHeader: Bool) -> Color {
        tile.isActive && !isHeader ? .white.opacity(0.8) : .secondary
    }

    private var column: some View {
        VStack(spacing: 1) {
            icon(side: 26)
            Text(tile.name)
                .font(.caption2.weight(.medium))
                .lineLimit(detail == nil ? 2 : 1)
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(secondaryStyle(isHeader: false))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
        }
        .multilineTextAlignment(.center)
        .opacity(tile.isDimmed ? 0.5 : 1)
    }

    /// `isHeader`: above the slider, where the accent colour is on the icon and not on the whole tile.
    private func row(isHeader: Bool) -> some View {
        HStack(spacing: isHeader ? 8 : 10) {
            icon(side: isHeader ? 28 : 36, isFilled: isHeader && tile.isActive)
            VStack(alignment: .leading, spacing: isHeader ? 0 : 2) {
                Text(tile.name)
                    .font(isHeader ? .caption.weight(.semibold) : .subheadline.weight(.medium))
                    .lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(isHeader ? .caption2 : .caption)
                        .foregroundStyle(secondaryStyle(isHeader: isHeader))
                        .lineLimit(isHeader ? 1 : 2)
                        .minimumScaleFactor(0.75)
                }
            }
            Spacer(minLength: 0)
        }
        .opacity(tile.isDimmed ? 0.5 : 1)
    }

    /// Shows progress instead of the symbol while a command runs.
    private func icon(side: CGFloat, isFilled: Bool = false) -> some View {
        ZStack {
            if tile.isSending {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: tile.symbolName)
                    .font(.system(size: side * 0.5))
                    .foregroundStyle(tile.isActive ? .white : .primary)
            }
        }
        .frame(width: side, height: side)
        .background(plate(isFilled: isFilled), in: .circle)
        .accessibilityHidden(true)
    }

    /// `isFilled` on the neutral tile above a slider, translucent on a tile in the accent colour.
    private func plate(isFilled: Bool) -> AnyShapeStyle {
        if isFilled { return AnyShapeStyle(Color.accentColor) }
        return tile.isActive ? AnyShapeStyle(.white.opacity(0.3)) : AnyShapeStyle(.quaternary)
    }

    private func slider(_ percent: Int) -> some View {
        MixerSlider(
            value: Double(percent),
            height: 18,
            leadingSymbol: "sun.min",
            trailingSymbol: "sun.max.fill",
            label: tile.name + ", " + "Brightness".localized(),
            onChange: onBrightnessChanged,
            onCommit: onBrightnessCommitted
        )
        .disabled(!tile.isEnabled)
        // `MixerSlider` is gesture-driven, which `.disabled` alone does not stop.
        .allowsHitTesting(tile.isEnabled)
        .opacity(tile.isEnabled ? 1 : 0.4)
        // A lost connection interrupts a drag without an end, and `MixerSlider` would keep the dragged value.
        .id(tile.isEnabled)
    }
}
