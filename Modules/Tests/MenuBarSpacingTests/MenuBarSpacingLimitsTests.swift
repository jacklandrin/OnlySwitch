import Foundation
import Testing
@testable import MenuBarSpacing

struct MenuBarSpacingLimitsTests {
    @Test func rangeAndDefault() {
        #expect(MenuBarSpacingLimits.range == 0...24)
        #expect(MenuBarSpacingLimits.defaultValue == 16)
    }

    @Test(arguments: [
        (-1.0, 0), (0, 0), (7.4, 7), (7.6, 8), (16, 16), (24, 24), (24.4, 24), (1e300, 24), (-1e300, 0),
        (.nan, 16), (.infinity, 16), (-.infinity, 16),
    ])
    func clampedRoundsAndLimits(value: Double, expected: Int) {
        #expect(MenuBarSpacingLimits.clamped(value) == expected)
    }

    /// The Only Control slider works in 0...100.
    @Test(arguments: 0...24)
    func percentSliderRoundTrips(spacing: Int) {
        let percent = Double(spacing) / 24 * 100
        #expect(MenuBarSpacingLimits.clamped(percent / 100 * 24) == spacing)
    }

    @Test(arguments: [(0, 0), (8, 8), (15, 15), (16, 16), (17, 16), (24, 16)])
    func selectionPaddingStopsAtTheDefault(spacing: Int, expected: Int) {
        #expect(MenuBarSpacingLimits.selectionPadding(for: spacing) == expected)
    }
}

struct MenuBarSpacingClientTests {
    @Test(arguments: [true, false])
    func builtInClientsAreInert(isLive: Bool) async {
        let client = isLive ? MenuBarSpacingClient.liveValue : .testValue
        #expect(await client.load() == .init(spacing: 16, ownAppIsPending: false))
        #expect(await client.scan().apps.isEmpty)
        var reports = 0
        for await _ in await client.apply(["com.example.app|1|1"]) { reports += 1 }
        #expect(reports == 0)
    }
}
