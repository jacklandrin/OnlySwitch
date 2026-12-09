import ComposableArchitecture
import DisplayBrightness
import Extensions
import OnlyControl
import SwiftUI

/// Brightness sliders. The brightness host is started by the reducer, not this view.
struct BrightnessModuleView: View {
    let store: StoreOf<DisplayBrightnessFeature>
    let size: OnlyControlModuleSize
    let entry: OnlyControlCatalogEntry
    let onShowDetails: () -> Void

    var body: some View {
        WithPerceptionTracking {
            OnlyControlModuleSurface(title: entry.title) {
                OnlyControlModuleHeader(entry: entry, onShowDetails: onShowDetails)
                Spacer(minLength: 0)
                let displays = visibleDisplays
                if displays.isEmpty {
                    Text("Display disconnected".localized())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(displays) { display in
                        BrightnessDisplayRow(store: store, display: display, showsName: displays.count > 1 || size == .large)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// Built-in display first. Wide and banner show one display, large up to three.
    private var visibleDisplays: [BrightnessDisplay] {
        let all = store.snapshot.displays
        let ordered = all.filter(\.isBuiltIn) + all.filter { !$0.isBuiltIn }
        return Array(ordered.prefix(size == .large ? 3 : 1))
    }
}

private struct BrightnessDisplayRow: View {
    let store: StoreOf<DisplayBrightnessFeature>
    let display: BrightnessDisplay
    let showsName: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if showsName {
                Text(display.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            if display.control == .unavailable {
                Text("Unavailable".localized()).font(.caption).foregroundStyle(.secondary)
            } else {
                MixerSlider(
                    value: display.level * 100,
                    leadingSymbol: "sun.min",
                    trailingSymbol: "sun.max.fill",
                    label: display.name + ", " + "Brightness".localized(),
                    onChange: { store.send(.levelChanged(screenID: display.id, level: $0 / 100)) },
                    onCommit: { store.send(.levelChanged(screenID: display.id, level: $0 / 100)) }
                )
            }
        }
    }
}
