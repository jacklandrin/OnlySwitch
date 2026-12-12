import ComposableArchitecture
import Foundation
import OSLog

private let logger = Logger(subsystem: "jacklandrin.OnlySwitchRemote", category: "Customize")

extension RemoteCustomizeFeature {
    func load(macID: UUID, generation: UInt64) -> Effect<Action> {
        .run { [persistence] send in
            let result: LoadResult
            do {
                if let layout = try await persistence.loadCustomizeLayout(macID) {
                    result = .loaded(layout)
                } else {
                    // A read error must not masquerade as missing storage and overwrite saved choices.
                    let dashboard = try await persistence.loadLayout(macID)
                    let catalog = try? await persistence.loadCatalog(macID)
                    try Task.checkCancellation()
                    result = .missing(seed: .seeded(macID: macID, dashboard: dashboard, catalog: catalog))
                }
            } catch is CancellationError {
                return
            } catch {
                logger.error("Customize layout could not be loaded: \(error.localizedDescription)")
                result = .unreadable
            }
            await send(.layoutLoaded(generation, macID, result))
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    func applyLoad(_ result: LoadResult, macID: UUID, state: inout State) -> Effect<Action> {
        switch result {
        case let .loaded(layout) where layout.version <= MacCustomizeLayout.currentVersion:
            state.layout = layout
            state.storage = .loaded
            return .none
        case .loaded, .unreadable:
            // Unreadable or newer data: show an empty page and never write it back automatically.
            state.layout = MacCustomizeLayout(macID: macID)
            state.storage = .unreadable
            return .none
        case let .missing(seed):
            var initial = seed
            if state.isEntitled == false {
                // Only a new import is capped. Preserve the first known, unique entries in display order.
                let selectedIDs = Set(seed.modules.prefix(Self.freeControlLimit).map(\.id))
                var seen = Set<String>()
                initial.entries = seed.entries.filter {
                    selectedIDs.contains($0.id) && seen.insert($0.id).inserted
                }
            }
            state.layout = initial
            state.storage = .loaded
            return save(initial)
        }
    }

    func mutate(_ state: inout State, _ change: (inout MacCustomizeLayout) -> Void) -> Effect<Action> {
        guard state.canEdit, var layout = state.layout else { return .none }
        change(&layout)
        guard layout != state.layout else { return .none }
        state.layout = layout
        return save(layout)
    }

    func save(_ layout: MacCustomizeLayout) -> Effect<Action> {
        .run { [persistence] send in
            do {
                try await persistence.saveCustomizeLayout(layout)
                await send(.saveFinished(macID: layout.macID, succeeded: true))
            } catch is CancellationError {
                return
            } catch {
                logger.error("Customize layout could not be saved: \(error.localizedDescription)")
                await send(.saveFinished(macID: layout.macID, succeeded: false))
            }
        }
        .cancellable(id: CancelID.save(layout.macID), cancelInFlight: true)
    }
}
