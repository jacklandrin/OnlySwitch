import Foundation
import OnlySwitchPersistence

/// Where radio stations and the selected station live (Core Data and `Preferences`), behind closures
/// so the playback controller can be tested without either.
struct RadioStationCatalog: Sendable {
    var stations: @Sendable @MainActor () -> [RadioStationRecord]
    var selectedID: @Sendable @MainActor () -> UUID?
    var setSelectedID: @Sendable @MainActor (UUID) -> Void
}

extension RadioStationCatalog {
    /// `Preferences.radioStationID` stores `UUID.uuidString`; nil, empty or malformed values mean "no selection".
    static func selectedID(fromStored stored: String?) -> UUID? {
        stored.flatMap { UUID(uuidString: $0) }
    }

    /// The `Preferences.radioStationID` representation of `id` (unchanged format: `uuidString`).
    static func storedValue(for id: UUID) -> String {
        id.uuidString
    }

    static let live = Self(
        stations: {
            RadioStations.fetchResult.compactMap { station in
                guard let id = station.id, let title = station.title, let url = station.url else { return nil }
                return RadioStationRecord(id: id, title: title, url: url)
            }
        },
        selectedID: { selectedID(fromStored: Preferences.shared.radioStationID) },
        setSelectedID: { Preferences.shared.radioStationID = storedValue(for: $0) }
    )
}
