#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

/// One entity with its control. A switch shows what Home Assistant reports, never the wish.
struct HomeAssistantEntityRow: View {
    let store: StoreOf<HomeAssistantFeature>
    let id: HomeAssistantEntityID

    /// Always one view, as in `HomeAssistantSelectionRow`, so that the lazy stack around it stays lazy.
    var body: some View {
        VStack(spacing: 0) {
            if let entity = store.home.entities[id] {
                VStack(alignment: .leading, spacing: 6) {
                    summary(entity)
                    if entity.control == .light(dimmable: true) {
                        brightnessSlider(entity)
                    }
                    if let error = store.errors[id] {
                        HomeAssistantNotice(key: HomeAssistantStrings.key(for: error))
                    }
                }
                .padding(10)
                .modifier(HomeAssistantSurface())
            }
        }
    }

    private func summary(_ entity: HomeAssistantEntity) -> some View {
        HStack(spacing: 8) {
            Image(systemName: entity.symbolName)
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entity.name)
                    .lineLimit(2)
                if let text = entity.stateText {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            // Read-only rows are one element; controls carry the name themselves.
            .accessibilityElement(children: .combine)
            .accessibilityHidden(entity.control != .readOnly)
            Spacer(minLength: 8)
            if store.inFlight.contains(id) {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Sending command".localized())
            }
            control(entity)
        }
    }

    @ViewBuilder
    private func control(_ entity: HomeAssistantEntity) -> some View {
        switch entity.control {
        case .toggle, .light:
            Toggle(
                entity.name,
                isOn: Binding(
                    get: { entity.state == .on },
                    set: { store.send(.actionTapped(id, $0 ? .turnOn : .turnOff)) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(!store.state.canOperate(id))
            .accessibilityValue(entity.stateText ?? "")
        case .run:
            button("Run", action: .run, entity: entity)
        case .press:
            button("Press", action: .press, entity: entity)
        case .readOnly:
            EmptyView()
        }
    }

    private func button(_ key: String, action: HomeAssistantAction, entity: HomeAssistantEntity) -> some View {
        Button(key.localized()) { store.send(.actionTapped(id, action)) }
            .controlSize(.small)
            .disabled(!store.state.canOperate(id))
            .accessibilityLabel(key.localized() + ", " + entity.name)
            .accessibilityValue(entity.stateText ?? "")
    }

    private func brightnessSlider(_ entity: HomeAssistantEntity) -> some View {
        let percent = store.state.brightnessPercent(of: id)
        let label = (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)))
        return HStack(spacing: 8) {
            Slider(
                value: Binding(
                    get: { Double(percent) },
                    set: { store.send(.brightnessChanged(id, $0)) }
                ),
                in: 0...100
            ) {
                Text("Brightness".localized())
            } onEditingChanged: { isEditing in
                if !isEditing { store.send(.brightnessCommitted(id)) }
            }
            .labelsHidden()
            .disabled(!store.state.canOperate(id))
            .accessibilityLabel(entity.name + ", " + "Brightness".localized())
            .accessibilityValue(label)
            // A VoiceOver step is complete in itself; arrow keys are committed by `idleDrag`.
            .accessibilityAdjustableAction { direction in
                let step: Double = direction == .increment ? 10 : -10
                store.send(.brightnessChanged(id, Double(percent) + step))
                store.send(.brightnessCommitted(id))
            }
            Text(label)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 38, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}
#endif
