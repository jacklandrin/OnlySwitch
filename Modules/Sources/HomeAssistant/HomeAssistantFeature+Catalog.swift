import ComposableArchitecture
import Foundation

extension HomeAssistantFeature {
    /// One element for every change of `catalogRevision` or `selected` after this call, never for a state, a phase,
    /// a search or the hidden option. Changes that were not read yet become one element.
    @MainActor
    public static func catalogChanges(of store: StoreOf<HomeAssistantFeature>) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            // Subscribes here, before this returns. The first value is the present one and no change.
            let subscription = UncheckedSendable(
                store.publisher
                    .map { CatalogVersion(revision: $0.catalogRevision, selected: $0.selected) }
                    .removeDuplicates()
                    .dropFirst()
                    .sink { _ in continuation.yield() }
            )
            continuation.onTermination = { _ in subscription.value.cancel() }
        }
    }
}

private struct CatalogVersion: Equatable {
    let revision: UInt64
    let selected: Set<HomeAssistantEntityID>
}

extension HomeAssistantEntityID {
    /// The symbol of the domain, as for an entity that is off.
    public var symbolName: String {
        switch domain {
        case "light": "lightbulb"
        case "switch", "input_boolean": "power"
        case "fan": "fan"
        case "scene": "theatermasks"
        case "script": "scroll"
        case "button": "button.programmable"
        case "lock": "lock"
        case "sensor", "binary_sensor": "sensor"
        default: "circle.grid.2x2"
        }
    }
}
