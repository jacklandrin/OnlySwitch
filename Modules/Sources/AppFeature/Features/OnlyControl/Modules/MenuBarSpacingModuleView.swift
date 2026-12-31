import ComposableArchitecture
import Extensions
import MenuBarSpacing
import OnlyControl
import SwiftUI

/// The spacing slider. Its host is started by the reducer, not this view. It never restarts apps.
struct MenuBarSpacingModuleView: View {
    let store: StoreOf<MenuBarSpacingFeature>
    let entry: OnlyControlCatalogEntry
    let onShowDetails: () -> Void

    var body: some View {
        WithPerceptionTracking {
            OnlyControlModuleSurface(title: entry.title) {
                OnlyControlModuleHeader(entry: entry, onShowDetails: onShowDetails)
                Spacer(minLength: 0)
                // One block, so that both rows fit a single grid cell of about 83 pt.
                VStack(alignment: .leading, spacing: 2) {
                    slider
                    HStack(spacing: 6) {
                        Text(String(format: "%lld points".localized(), store.spacing))
                            .monospacedDigit()
                        Spacer(minLength: 0)
                        pending
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onShowDetails)
                }
            }
        }
    }

    private var slider: some View {
        MixerSlider(
            value: Double(store.spacing) / Double(MenuBarSpacingLimits.range.upperBound) * 100,
            height: 18,
            leadingSymbol: "arrow.right.and.line.vertical.and.arrow.left",
            trailingSymbol: "arrow.left.and.line.vertical.and.arrow.right",
            label: "Menu Bar Spacing".localized(),
            onChange: change,
            onCommit: { value in
                change(value)
                store.send(.spacingCommitted)
            }
        )
        .disabled(store.isApplying)
    }

    @ViewBuilder private var pending: some View {
        let count = store.pendingApps.count
        if count > 0 {
            let description = String(format: "%lld apps still use the old spacing (estimated).".localized(), count)
            Label("\(count)", systemImage: "clock.arrow.circlepath")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.orange)
                .help(description)
                .accessibilityLabel(description)
        }
    }

    private func change(_ percent: Double) {
        let upper = Double(MenuBarSpacingLimits.range.upperBound)
        store.send(.spacingChanged(Double(MenuBarSpacingLimits.clamped(percent / 100 * upper))))
    }
}
