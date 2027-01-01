#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

/// Ticks a whole device. It is mixed while only some of its listed entities are ticked.
struct HomeAssistantGroupCheckbox: View {
    let store: StoreOf<HomeAssistantFeature>
    let section: HomeAssistantSection.Kind
    let group: HomeAssistantDeviceGroup
    let title: String

    var body: some View {
        Toggle(sources: sources, isOn: \.self) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
        }
        .toggleStyle(.checkbox)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A checkbox shows "mixed" when its sources disagree. It sets every source on a click, so only the
    /// first one sends.
    private var sources: [Binding<Bool>] {
        let values = switch store.state.selection(of: group) {
        case .none: [false]
        case .some: [true, false]
        case .all: [true]
        }
        return values.enumerated().map { index, value in
            Binding(
                get: { value },
                set: { _ in
                    if index == 0 {
                        store.send(.groupSelectionToggled(section: section, deviceID: group.deviceID))
                    }
                }
            )
        }
    }
}

/// One entity with its checkbox and what Home Assistant reports.
struct HomeAssistantSelectionRow: View {
    let store: StoreOf<HomeAssistantFeature>
    let id: HomeAssistantEntityID
    let isInGroup: Bool

    /// Always one view, also without the entity. With a bare `if`, the lazy stack needs the body of every row it
    /// scrolls past to count its views and keeps them all, so each batch of states would update thousands of rows.
    var body: some View {
        VStack(spacing: 0) {
            if let entity = store.home.entities[id] {
                Toggle(
                    isOn: Binding(
                        get: { store.selected.contains(id) },
                        set: { _ in store.send(.entitySelectionToggled(id)) }
                    )
                ) {
                    HStack(spacing: 8) {
                        Image(systemName: entity.symbolName)
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                            .accessibilityHidden(true)
                        Text(entity.name)
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        if let text = entity.stateText {
                            Text(text)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .toggleStyle(.checkbox)
                .accessibilityLabel([entity.name, entity.stateText].compactMap(\.self).joined(separator: ", "))
                .padding(.leading, isInGroup ? 36 : 16)
                .padding(.trailing, 16)
                .padding(.vertical, 5)
                .overlay(alignment: .bottom) {
                    Divider().padding(.leading, isInGroup ? 36 : 16).padding(.trailing, 16)
                }
            }
        }
    }
}
#endif
