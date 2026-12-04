import Foundation
import OnlyWidgetFeature
import Testing

struct WidgetSwitchStatusTests {
    @Test
    func distinguishesOffFromMissingOrExpiredState() throws {
        let updatedAt = Date(timeIntervalSince1970: 100)
        let snapshot = WidgetSwitchStatusSnapshot(
            states: ["1": .off, "2": .on, "16": .unknown], updatedAt: updatedAt
        )
        let decoded = try JSONDecoder().decode(
            WidgetSwitchStatusSnapshot.self, from: JSONEncoder().encode(snapshot)
        )

        #expect(decoded.state(for: "1", at: updatedAt) == .off)
        #expect(decoded.state(for: "2", at: updatedAt) == .on)
        #expect(decoded.state(for: "16", at: updatedAt) == .unknown)
        #expect(decoded.state(for: "4", at: updatedAt) == .unknown)
        #expect(decoded.state(for: "2", at: updatedAt.addingTimeInterval(3_599)) == .on)
        #expect(decoded.state(for: "2", at: snapshot.expiresAt) == .unknown)
    }
}
