import Foundation
@testable import AppFeature

/// A `RadioStationCatalog` backed by an array and a recorded selection instead of Core Data and Preferences.
@MainActor
final class InMemoryRadioCatalog {
    var stations: [RadioStationRecord]
    private(set) var selectedID: UUID?
    private(set) var writes: [UUID] = []

    init(stations: [RadioStationRecord], selectedID: UUID?) {
        self.stations = stations
        self.selectedID = selectedID
    }

    var catalog: RadioStationCatalog {
        RadioStationCatalog(
            stations: { [self] in stations },
            selectedID: { [self] in selectedID },
            setSelectedID: { [self] id in
                selectedID = id
                writes.append(id)
            }
        )
    }
}
