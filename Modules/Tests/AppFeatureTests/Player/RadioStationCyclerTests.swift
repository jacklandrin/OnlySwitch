import Testing
import Foundation
@testable import AppFeature

struct RadioStationCyclerTests {
    private static let stations = (0..<3).map {
        RadioStationRecord(id: SequentialUUIDs.id($0), title: "Station \($0)", url: "https://radio.example.com/\($0)")
    }

    @Test func nextAdvancesToFollowingStation() {
        let next = RadioStationCycler.station(after: Self.stations[0].id, in: Self.stations, direction: .next)
        #expect(next == Self.stations[1])
    }

    @Test func previousMovesToPrecedingStation() {
        let previous = RadioStationCycler.station(after: Self.stations[2].id, in: Self.stations, direction: .previous)
        #expect(previous == Self.stations[1])
    }

    @Test func nextWrapsToFirst() {
        let next = RadioStationCycler.station(after: Self.stations[2].id, in: Self.stations, direction: .next)
        #expect(next == Self.stations[0])
    }

    @Test func previousWrapsToLast() {
        let previous = RadioStationCycler.station(after: Self.stations[0].id, in: Self.stations, direction: .previous)
        #expect(previous == Self.stations[2])
    }

    @Test(arguments: [ChangeTrackAction.next, .previous])
    func unknownIDReturnsNil(direction: ChangeTrackAction) {
        let unknown = UUID(uuidString: "99999999-9999-9999-9999-999999999999")!
        #expect(RadioStationCycler.station(after: unknown, in: Self.stations, direction: direction) == nil)
    }

    @Test(arguments: [ChangeTrackAction.next, .previous])
    func singleStationReturnsItself(direction: ChangeTrackAction) {
        let only = [Self.stations[1]]
        #expect(RadioStationCycler.station(after: only[0].id, in: only, direction: direction) == only[0])
    }

    @Test(arguments: [ChangeTrackAction.next, .previous])
    func emptyReturnsNil(direction: ChangeTrackAction) {
        #expect(RadioStationCycler.station(after: Self.stations[0].id, in: [], direction: direction) == nil)
    }
}
