import Foundation

struct RadioStationRecord: Equatable, Sendable {
    var id: UUID
    var title: String
    var url: String
}

enum RadioStationCycler {
    /// The neighbouring station in `direction`, wrapping around; nil when `id` is unknown or the list is empty.
    static func station(after id: UUID, in stations: [RadioStationRecord],
                        direction: ChangeTrackAction) -> RadioStationRecord? {
        guard let index = stations.firstIndex(where: { $0.id == id }) else { return nil }
        let count = stations.count
        switch direction {
        case .next: return stations[(index + 1) % count]
        case .previous: return stations[(index - 1 + count) % count]
        }
    }
}
