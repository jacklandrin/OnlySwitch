import Testing
import Foundation
@testable import AppFeature

/// `Preferences.radioStationID` stays a `String?` holding `uuidString`; the catalog converts it.
struct RadioStationCatalogTests {
    private static let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00CF4FC964FF")!

    @Test func storedUUIDStringDecodes() {
        #expect(RadioStationCatalog.selectedID(fromStored: Self.id.uuidString) == Self.id)
    }

    @Test func lowercaseUUIDStringDecodes() {
        #expect(RadioStationCatalog.selectedID(fromStored: Self.id.uuidString.lowercased()) == Self.id)
    }

    @Test(arguments: [nil, "", "not-a-uuid", "6F9619FF-8B86-D011-B42D", " 6F9619FF-8B86-D011-B42D-00CF4FC964FF"] as [String?])
    func missingOrMalformedStoredValueMeansNoSelection(stored: String?) {
        #expect(RadioStationCatalog.selectedID(fromStored: stored) == nil)
    }

    @Test func storedValueKeepsUUIDStringFormat() {
        #expect(RadioStationCatalog.storedValue(for: Self.id) == "6F9619FF-8B86-D011-B42D-00CF4FC964FF")
    }

    @Test func storedValueRoundTrips() {
        let stored = RadioStationCatalog.storedValue(for: Self.id)
        #expect(RadioStationCatalog.selectedID(fromStored: stored) == Self.id)
    }
}
