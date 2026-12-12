import ComposableArchitecture
import Foundation

extension RemoteAppFeature {
    /// A first import waiting for the initial membership result, never a saved layout.
    struct CustomizeSeed: Equatable, Sendable {
        let generation: UInt64
        let macID: UUID
        let seed: MacCustomizeLayout
    }

    /// StoreKit and local layout loading start independently. Do not persist a free cap for a Plus
    /// subscriber merely because the local file read won that startup race.
    func deferCustomizeSeed(_ action: Action, state: inout State) -> Bool {
        guard state.plusAccess.hasResolvedEntitlement == false, state.plusAccess.canAccess == false,
              case let .customize(.layoutLoaded(generation, macID, .missing(seed))) = action,
              seed.modules.count > RemoteCustomizeFeature.freeControlLimit,
              state.selectedMacID == macID, state.customize.macID == macID,
              state.customize.loadGeneration == generation, state.customize.storage == .notLoaded
        else { return false }
        state.pendingCustomizeSeed = CustomizeSeed(generation: generation, macID: macID, seed: seed)
        return true
    }

    /// Revalidate the load context before replay; the child validates it again when the action arrives.
    func releaseCustomizeSeed(_ state: inout State) -> Effect<Action> {
        guard let pending = state.pendingCustomizeSeed else { return .none }
        guard state.selectedMacID == pending.macID, state.customize.macID == pending.macID,
              state.customize.loadGeneration == pending.generation, state.customize.storage == .notLoaded
        else {
            state.pendingCustomizeSeed = nil
            return .none
        }
        guard state.plusAccess.hasResolvedEntitlement || state.plusAccess.canAccess else { return .none }
        state.pendingCustomizeSeed = nil
        return .send(.customize(.layoutLoaded(pending.generation, pending.macID, .missing(seed: pending.seed))))
    }
}
