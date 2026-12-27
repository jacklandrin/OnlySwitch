import Darwin
import Testing
@testable import AppFeature

struct HideWindowsSwitchTests {
    private func order(_ apps: [pid_t], frontmost: pid_t?, windowOwners: [pid_t]) -> [pid_t] {
        HideWindowsSwitch.frontToBack(apps, processIdentifier: { $0 }, frontmost: frontmost, windowOwners: windowOwners)
    }

    @Test func appsFollowTheirFrontmostWindow() {
        #expect(order([1, 2, 3], frontmost: 3, windowOwners: [3, 1, 3, 2, 1]) == [3, 1, 2])
    }

    @Test func theActiveAppComesFirstEvenWithoutAWindow() {
        #expect(order([1, 2, 3], frontmost: 2, windowOwners: [3, 1]) == [2, 3, 1])
    }

    @Test func appsWithoutAVisibleWindowKeepTheirOrderAtTheEnd() {
        #expect(order([4, 1, 5, 2], frontmost: nil, windowOwners: [2, 1, 99]) == [2, 1, 4, 5])
    }
}
