import CoreGraphics
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct MenuBarRowInventoryTests {
    private let spy = RowAXSpy()
    private let inventory: MenuBarRowInventory
    private let first = item("first", pid: 1, x: 10)
    private let second = item("second", pid: 2, x: 20)

    init() {
        inventory = MenuBarRowInventory(client: spy.client)
    }

    @Test("A complete list is validated without rediscovery")
    func completeList() async {
        inventory.publish([first, second])
        #expect(await inventory.hidden(display: 1, allowed: ["app"]) == [first, second])
        #expect(spy.validations == [[first, second]])
        #expect(spy.discoveries.isEmpty)
    }

    @Test("An empty list is rediscovered in place and kept for the next open")
    func emptyList() async {
        spy.discovered = [first, second]
        #expect(await inventory.hidden(display: 1, allowed: ["app"]) == [first, second])
        #expect(spy.discoveries == [
            .init(display: 1, markerX: .greatestFiniteMagnitude, allowed: ["app"])
        ])
        // Only the discovered items need validating; there was nothing known beforehand.
        #expect(spy.validations == [[first, second]])
        #expect(inventory.items == [first, second])

        #expect(await inventory.hidden(display: 1, allowed: ["app"]) == [first, second])
        #expect(spy.discoveries.count == 1)
    }

    @Test("A missing item triggers rediscovery and its replacement is kept for the next open")
    func missingItem() async {
        let relaunched = item("second", pid: 3, x: 20)
        inventory.publish([first, second])
        spy.validate = { [second] in $0.filter { $0 != second } }
        spy.discovered = [relaunched]
        #expect(await inventory.hidden(display: 1, allowed: ["app"]) == [first, relaunched])
        #expect(inventory.items == [first, relaunched])

        #expect(await inventory.hidden(display: 1, allowed: ["app"]) == [first, relaunched])
        #expect(spy.discoveries.count == 1)
    }

    @Test("A transient empty validation recovers on the next open")
    func transientValidationFailure() async {
        inventory.publish([first])
        spy.validate = { _ in [] }
        spy.discovered = [first]
        #expect(await inventory.hidden(display: 1, allowed: ["app"]).isEmpty)
        #expect(inventory.items == [first])

        spy.validate = { $0 }
        #expect(await inventory.hidden(display: 1, allowed: ["app"]) == [first])
    }

    @Test("A failed validation followed by partial discovery loses no known item")
    func partialDiscoveryAfterFailedValidation() async {
        inventory.publish([first, second])
        spy.validate = { [spy] in spy.discoveries.isEmpty ? [] : $0 }
        spy.discovered = [first]
        #expect(await inventory.hidden(display: 1, allowed: ["app"]) == [first, second])
        #expect(inventory.items == [first, second])
    }

    @Test("Rediscovery on one display keeps the items of the others")
    func rediscoveryKeepsOtherDisplays() async {
        let elsewhere = item("elsewhere", pid: 9, x: 5, display: 2)
        inventory.publish([elsewhere])
        spy.discovered = [first]
        #expect(await inventory.hidden(display: 1, allowed: ["app"]) == [first])
        #expect(inventory.items == [elsewhere, first])
    }

    @Test("The legacy spacer never rediscovers, even with empty or incomplete lists", arguments: [false, true])
    func legacyNeverDiscovers(hasKnownItems: Bool) async {
        inventory.publish(hasKnownItems ? [first, second] : [])
        spy.validate = { [second] in $0.filter { $0 != second } }
        spy.discovered = [second]
        #expect(await inventory.hidden(display: 1, allowed: nil) == (hasKnownItems ? [first] : []))
        #expect(spy.discoveries.isEmpty)
    }

    @Test("Items from another display are neither validated nor returned")
    func otherDisplay() async {
        inventory.publish([first, item("elsewhere", pid: 9, x: 5, display: 2)])
        #expect(await inventory.hidden(display: 1, allowed: ["app"]) == [first])
        #expect(spy.validations == [[first]])
        #expect(spy.discoveries.isEmpty)
    }

    @Test("Publishing during any lookup step discards the lookup", arguments: RowAXSpy.Step.allCases)
    fileprivate func publishDuringLookup(step: RowAXSpy.Step) async {
        let published = item("published", pid: 7, x: 30)
        inventory.publish([first])
        spy.validate = { [second] in $0.filter { $0 == second } }
        spy.discovered = [second]
        var didPublish = false
        spy.onStep = { [inventory] in
            guard $0 == step else { return }
            didPublish = true
            inventory.publish([published])
        }
        #expect(await inventory.hidden(display: 1, allowed: ["app"]).isEmpty)
        #expect(didPublish)
        #expect(inventory.items == [published])
    }

    @Test("Merging keeps the known instance so its captured image still matches")
    func mergeKeepsKnownInstance() {
        let moved = item("first", pid: 1, x: 99)
        #expect(MenuBarRowInventory.merge(fresh: [moved], kept: [first]) == [first])
    }

    @Test("Merging prefers fresh data for a process it covers")
    func mergeReplacesStaleItems() {
        // Same bundle, key and pid, but a different launch means the pid was reused.
        let relaunched = item("first", pid: 1, x: 10, launched: 500)
        #expect(MenuBarRowInventory.merge(fresh: [relaunched], kept: [first]) == [relaunched])
        // The process is present in the fresh list, but this extra is gone.
        let removed = item("removed", pid: 2, x: 15)
        #expect(MenuBarRowInventory.merge(fresh: [second], kept: [removed]) == [second])
    }

    @Test("Merging retains absent processes and sorts by position with unknown frames last")
    func mergeRetainsAndSorts() {
        let unknown = item("unknown", pid: 4, x: nil)
        let third = item("third", pid: 3, x: 30)
        #expect(
            MenuBarRowInventory.merge(fresh: [unknown, third, first], kept: [second])
                == [first, second, third, unknown]
        )
    }
}

private func item(
    _ key: String, pid: Int32, x: CGFloat?, display: UInt32 = 1, launched: TimeInterval = 100
) -> MenuBarRowItem {
    MenuBarRowItem(
        bundle: "bundle.\(key)", key: key, pid: pid, name: key, display: display,
        launched: Date(timeIntervalSince1970: launched),
        captureFrame: x.map { CGRect(x: $0, y: 0, width: 8, height: 24) }
    )
}

@MainActor
private final class RowAXSpy {
    enum Step: CaseIterable, Sendable {
        case validation, discovery, confirmation
    }

    struct Discovery: Equatable {
        let display: UInt32
        let markerX: CGFloat
        let allowed: Set<String>?
    }

    var discovered: [MenuBarRowItem] = []
    var validate: ([MenuBarRowItem]) -> [MenuBarRowItem] = { $0 }
    var onStep: (Step) -> Void = { _ in }
    private(set) var discoveries: [Discovery] = []
    private(set) var validations: [[MenuBarRowItem]] = []

    var client: MenuBarRowAX {
        MenuBarRowAX(
            discover: { await self.discover(display: $0, markerX: $1, allowed: $2) },
            activate: { _, _ in
                Issue.record("Opening the second row must not activate an item")
                return .unavailable
            },
            showMenu: { _, _ in
                Issue.record("Opening the second row must not open an item's menu")
                return .unavailable
            },
            hidden: { await self.hidden($0) }
        )
    }

    private func discover(display: UInt32, markerX: CGFloat, allowed: Set<String>?) -> [MenuBarRowItem] {
        discoveries.append(Discovery(display: display, markerX: markerX, allowed: allowed))
        onStep(.discovery)
        return discovered
    }

    private func hidden(_ items: [MenuBarRowItem]) -> [MenuBarRowItem] {
        validations.append(items)
        onStep(discoveries.isEmpty ? .validation : .confirmation)
        return validate(items)
    }
}
