import ApplicationServices
import Foundation
import Testing
@testable import AppFeature

struct MenuBarRowAXTests {
    private func item(_ key: String, bundle: String = "test") -> MenuBarRowItem {
        MenuBarRowItem(bundle: bundle, key: key, pid: 10, name: "Example", display: 1)
    }

    @Test(arguments: ["com.apple.TextInputMenuAgent", "com.stablyai.orca.menu-bar"])
    func eligibleMenuAgentsRespectOwnBundleAndVisibleAllowlist(bundle: String) {
        #expect(MenuBarRowProcess.isEligible(bundle: bundle, own: nil, allowed: nil))
        #expect(MenuBarRowProcess.isEligible(bundle: bundle, own: "self", allowed: ["other"]))
        #expect(!MenuBarRowProcess.isEligible(bundle: bundle, own: "self", allowed: [bundle]))
        #expect(!MenuBarRowProcess.isEligible(bundle: bundle, own: bundle, allowed: nil))
    }

    @Test(arguments: ["com.apple.TextInputSwitcher", "com.apple.TextInputMenuAgent.helper"])
    func excludesSimilarAppleInputBundles(bundle: String) {
        #expect(!MenuBarRowProcess.isEligible(bundle: bundle, own: nil, allowed: nil))
    }

    @Test func filtersBeforeOrdering() {
        let first = item("a")
        let second = item("b")
        let duplicate = item("c")
        let allowed = item("d", bundle: "visible")
        let own = item("e", bundle: "own")
        let records = [(second, CGFloat(35)), (first, 10), (duplicate, 5), (duplicate, 51), (allowed, 25), (own, 20)]
        #expect(MenuBarRowAX.select(records, markerX: 50, own: "own", allowed: ["visible"]) == [first, second])
        #expect(MenuBarRowAX.select(records, markerX: 50, own: "own", allowed: nil) == [first, allowed, second])
    }

    @Test func requiresTwoConsecutiveStableSamples() {
        var gate = MenuBarRowAX.Layout()
        let frame = CGRect(x: 12, y: 1, width: 20, height: 20)
        let samples = [frame, nil, frame.offsetBy(dx: 2, dy: 0), frame, frame]
        let results = samples.map { gate.ready($0) }
        #expect(results == [false, false, false, false, true])
    }

    @Test func requiresObservedClose() {
        var lifecycle = MenuBarRowAX.MenuLifecycle()
        let results = [false, true, true, false].map { lifecycle.finished(open: $0) }
        #expect(results == [false, false, false, true])
    }

    @Test func selectionTracksOpenAndCloseWithPersistentMenuChild() throws {
        var lifecycle = MenuBarRowAX.MenuLifecycle()
        let results = try [false, true, false].map { selected in
            let open = try #require(MenuBarRowAX.MenuLifecycle.isOpen(
                expanded: nil, selected: selected, hasMenu: true
            ))
            #expect(open == selected)
            return lifecycle.finished(open: open)
        }
        #expect(results == [false, false, true])
    }

    @Test func explicitExpansionWinsAndMissingSignalsRemainUnknown() {
        typealias Menu = MenuBarRowAX.MenuLifecycle
        #expect(Menu.isOpen(expanded: false, selected: true, hasMenu: true) == false)
        #expect(Menu.isOpen(expanded: true, selected: false, hasMenu: false) == true)
        #expect(Menu.isOpen(expanded: nil, selected: nil, hasMenu: true) == true)
        #expect(Menu.isOpen(expanded: nil, selected: nil, hasMenu: false) == false)
        #expect(Menu.isOpen(expanded: nil, selected: nil, hasMenu: nil) == nil)
    }

    @Test func observesSuccessfulAndUncertainPressResultsOnly() {
        typealias Menu = MenuBarRowAX.MenuLifecycle
        #expect(Menu.shouldObserve(after: .success))
        #expect(Menu.shouldObserve(after: .cannotComplete))
        #expect(!Menu.shouldObserve(after: .actionUnsupported))
        #expect(!Menu.shouldObserve(after: .invalidUIElement))
        // Some apps open their panel and still report a failure.
        #expect(Menu.shouldObserve(after: .failure))
    }

    @Test func onlyUnavailableActivationRequiresReveal() {
        typealias Result = MenuBarRowAX.ActivationResult
        #expect(Result.unavailable.requiresReveal)
        #expect(!Result.finished.requiresReveal)
        #expect(!Result.unconfirmed.requiresReveal)
    }

    @Test func directPressOnlyAllowsFallbackForUnsupportedActions() {
        typealias Menu = MenuBarRowAX.MenuLifecycle
        #expect(Menu.pressFailure(after: .success) == nil)
        #expect(Menu.pressFailure(after: .cannotComplete) == nil)
        #expect(Menu.pressFailure(after: .actionUnsupported) == .unavailable)
        #expect(Menu.pressFailure(after: .notImplemented) == .unavailable)
        #expect(Menu.pressFailure(after: .invalidUIElement) == .unconfirmed)
        #expect(Menu.pressFailure(after: .failure) == nil)
        #expect(Menu.pressFailure(after: .apiDisabled) == .unconfirmed)
    }

    @Test func menuRebuildingIsOptInForClients() async {
        let client = MenuBarRowAX(discover: { _, _, _ in [] }, activate: { _, _ in .unavailable })
        let snapshot = MenuBarMenuSnapshot(id: UUID(), entries: [.init(id: 1, kind: .item, title: "Open")])
        #expect(await client.menu(item("menu")) == nil)
        #expect(await client.pick(item("menu"), snapshot, 1) == false)
    }

    @Test(arguments: [0, 1, 2])
    func neverRetriesRejectedPress(matches: Int) {
        var gate = MenuBarRowAX.Layout()
        let frame = CGRect(x: 12, y: 1, width: 20, height: 20)
        var calls = 0
        let current = Array(repeating: frame, count: matches)
        for _ in 0..<4 where gate.ready(frame) {
            let accepted = gate.pressOnce(matching: current) {
                calls += 1
                return false
            }
            #expect(!accepted)
        }
        #expect(calls == (matches == 1 ? 1 : 0))
    }

    @Test func validatesProcess() {
        var original = item("menu")
        original.launched = Date(timeIntervalSince1970: 123)
        #expect(MenuBarRowAX.matches(original, bundle: "test", launched: original.launched))
        #expect(!MenuBarRowAX.matches(original, bundle: "test", launched: Date(timeIntervalSince1970: 456)))
        #expect(!MenuBarRowAX.matches(original, bundle: "another", launched: original.launched))
        #expect(!MenuBarRowAX.matches(item("menu"), bundle: "test", launched: nil))
    }
}
