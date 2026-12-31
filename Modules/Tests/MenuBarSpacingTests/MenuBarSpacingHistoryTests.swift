import Foundation
import Testing
@testable import MenuBarSpacing

struct MenuBarSpacingHistoryTests {
    private func date(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

    @Test func initialValueAppliesToEveryDate() {
        let history = MenuBarSpacingHistory(initial: 16)
        #expect(history.value(at: .distantPast) == 16)
        #expect(history.value(at: .distantFuture) == 16)
    }

    @Test func changeAppliesFromItsExactDate() {
        var history = MenuBarSpacingHistory(initial: 16)
        history.record(8, at: date(100))
        #expect(history.value(at: date(99.999)) == 16)
        #expect(history.value(at: date(100)) == 8)
        #expect(history.value(at: date(101)) == 8)
    }

    @Test func returningToTheOldValueClearsThePendingState() {
        var history = MenuBarSpacingHistory(initial: 16)
        history.record(8, at: date(100))
        history.record(16, at: date(200))
        #expect(history.value(at: date(50)) == 16)
        #expect(history.value(at: date(150)) == 8)
        #expect(history.value(at: date(250)) == 16)
    }

    @Test func unchangedValuesAreNotRecorded() {
        var history = MenuBarSpacingHistory(initial: 16)
        history.record(16, at: date(50))
        #expect(history == MenuBarSpacingHistory(initial: 16))
        history.record(8, at: date(100))
        let once = history
        history.record(8, at: date(200))
        #expect(history == once)
    }

    @Test func fiftyChangesAreKept() {
        var history = MenuBarSpacingHistory(initial: 0)
        for index in 1...50 { history.record(index, at: date(Double(index))) }
        #expect(history.value(at: date(0)) == 0)
        #expect(history.value(at: date(1)) == 1)
        #expect(history.value(at: date(50)) == 50)
    }

    @Test func oldestChangesFoldIntoTheInitialValue() {
        var history = MenuBarSpacingHistory(initial: 0)
        for index in 1...60 { history.record(index, at: date(Double(index))) }
        #expect(history.value(at: date(0)) == 10)
        #expect(history.value(at: date(10.5)) == 10)
        #expect(history.value(at: date(11)) == 11)
        #expect(history.value(at: date(60)) == 60)
    }

    @Test func codingKeepsValuesAndDates() throws {
        var history = MenuBarSpacingHistory(initial: 16)
        history.record(8, at: date(100.25))
        history.record(4, at: date(200.5))
        let decoded = try JSONDecoder().decode(MenuBarSpacingHistory.self, from: JSONEncoder().encode(history))
        #expect(decoded == history)
    }
}
