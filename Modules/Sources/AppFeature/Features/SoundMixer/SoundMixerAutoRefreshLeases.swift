import Foundation

/// Reference-counts Sound Mixer polling so the menu panel and Only Control modules can overlap.
struct SoundMixerAutoRefreshLeases {
    enum Transition: Equatable { case start, stop, none }

    private var ids = Set<UUID>()
    var isEmpty: Bool { ids.isEmpty }

    mutating func set(_ id: UUID, active: Bool) -> Transition {
        let wasEmpty = ids.isEmpty
        if active { ids.insert(id) } else { ids.remove(id) }
        switch (wasEmpty, ids.isEmpty) {
        case (true, false): return .start
        case (false, true): return .stop
        default: return .none
        }
    }
}
