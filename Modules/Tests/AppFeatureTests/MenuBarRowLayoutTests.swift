import Extensions
import Foundation
import Testing
@testable import AppFeature

struct MenuBarRowLayoutTests {
    private typealias Layout = MenuBarRowLayout

    private func item(
        _ bundle: String, key: String = "id:status", pid: Int32 = 12, display: UInt32 = 1, sole: Bool = false
    ) -> MenuBarRowItem {
        MenuBarRowItem(
            bundle: bundle, key: key, pid: pid, name: "Private name", display: display,
            launched: Date(timeIntervalSince1970: Double(pid)),
            captureFrame: CGRect(x: Int(pid), y: 0, width: 24, height: 24), isOnlyExtra: sole
        )
    }

    private func id(_ bundle: String) -> MenuBarLayoutID {
        MenuBarLayoutID(bundle: bundle, key: "id:status")
    }

    @Test func initialAndResetFollowSystemOrder() throws {
        let a = item("a"), b = item("b")
        let system = [b, a]
        #expect(Layout.ordered(system, saved: []) == system)
        let saved = try #require(Layout.move(a, direction: -1, in: system, saved: []))
        #expect(Layout.ordered(system, saved: saved) == [a, b])
        #expect(Layout.ordered(system, saved: []) == system)
        #expect(!Layout.canMove(b, direction: -1, in: system))
        #expect(!Layout.canMove(a, direction: 1, in: system))
        #expect(Layout.move(b, direction: 0, in: system, saved: []) == nil)
        #expect(Layout.move(b, direction: 2, in: system, saved: []) == nil)
    }

    @Test func ambiguousAndUnverifiedItemsStayInPlace() throws {
        let a = item("a"), b = item("b")
        let locked = [
            item("duplicate"), item("duplicate", pid: 13),
            item("other", key: "title:Private"), item("other", key: "description:Changing")
        ]
        let system = [a] + locked + [b]
        #expect(!Layout.canEdit([a] + locked))
        #expect(Layout.canEdit(system))
        for entry in locked {
            #expect(!Layout.canMove(entry, direction: 1, in: system))
            #expect(Layout.move(entry, direction: -1, in: system, saved: []) == nil)
        }
        let saved = try #require(Layout.move(a, direction: 1, in: system, saved: []))
        #expect(saved == [id("b"), id("a")])
        #expect(Layout.ordered(system, saved: saved) == [b] + locked + [a])
    }

    @Test func missingItemsRetainSlotsAndNewItemsFollowInSystemOrder() throws {
        let a = item("a"), b = item("b"), c = item("c"), d = item("d"), e = item("e")
        let initial = [id("a"), id("b"), id("c")]
        let saved = try #require(Layout.move(c, direction: -1, in: [a, c], saved: initial))
        #expect(saved == [id("c"), id("b"), id("a")])
        #expect(Layout.ordered([e, a, d, b, c], saved: saved) == [c, b, a, e, d])
    }

    @Test func roundTripSurvivesProcessDisplayAndLabelChanges() throws {
        let single = item("a", key: "title:Private", sole: true)
        let other = item("b")
        let saved = try #require(Layout.move(single, direction: 1, in: [single, other], saved: []))
        let data = try JSONEncoder().encode(saved)
        let fields = try JSONDecoder().decode([[String: String]].self, from: data)
        #expect(fields == [["bundle": "b", "key": "id:status"], ["bundle": "a", "key": "single"]])
        let restored = try JSONDecoder().decode([MenuBarLayoutID].self, from: data)
        let newA = item("a", key: "description:New", pid: 47, display: 3, sole: true)
        let newB = item("b", pid: 98, display: 3)
        #expect(Layout.ordered([newA, newB], saved: restored) == [newB, newA])
    }

    @Test @MainActor func layoutStaysLocal() {
        let key = UserDefaults.Key.menuBarSecondRowOrder
        #expect(!UserDefaults.Key.exportableKeys.contains(key))
        #expect(!UserDefaults.Key.sharedExportableKeys.contains(key))
    }
}
