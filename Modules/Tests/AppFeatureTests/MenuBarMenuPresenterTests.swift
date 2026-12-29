import AppKit
import Testing
@testable import AppFeature

@MainActor
struct MenuBarMenuPresenterTests {
    private let snapshot = MenuBarMenuSnapshot(id: UUID(), entries: [
        .init(id: 1, kind: .label, title: "Connected", enabled: false),
        .init(id: 2, kind: .separator, enabled: false),
        .init(id: 3, kind: .item, title: "Notify", mark: .on, key: .init(character: "n", modifiers: [.command, .shift])),
        .init(id: 4, kind: .item, title: "Pause", enabled: false, mark: .mixed),
        .init(id: 5, kind: .submenu, title: "More", children: [.init(id: 6, kind: .item, title: "Open")])
    ])
    private let anchor = MenuBarPopupPlacement.Anchor(
        icon: CGRect(x: 600, y: 810, width: 36, height: 36),
        row: CGRect(x: 500, y: 790, width: 300, height: 78),
        visible: CGRect(x: 0, y: 0, width: 1440, height: 875),
        primaryMaxY: 900
    )

    @Test func buildsNativeMenu() throws {
        let menu = MenuBarMenuPresenter.menu(snapshot.entries, target: nil, action: nil)
        try #require(menu.items.count == 5)
        #expect(menu.autoenablesItems == false)
        #expect(menu.items.map(\.isSeparatorItem) == [false, true, false, false, false])
        #expect(menu.items[0].title == "Connected")
        #expect(menu.items[0].isEnabled == false)
        #expect(menu.items[2].isEnabled)
        #expect(menu.items[2].state == .on)
        #expect(menu.items[2].keyEquivalent == "n")
        #expect(menu.items[2].keyEquivalentModifierMask == [.command, .shift])
        #expect(menu.items[3].isEnabled == false)
        #expect(menu.items[3].state == .mixed)
        let submenu = try #require(menu.items[4].submenu)
        #expect(submenu.autoenablesItems == false)
        #expect(submenu.items.map(\.title) == ["Open"])
    }

    @Test("A choice is returned, also from a submenu", arguments: [3, 6])
    func returnsChoice(id: Int) async {
        let fixture = PresenterFixture()
        fixture.track = { menu in
            fixture.choose(id, in: menu)
            return true
        }
        #expect(await fixture.presenter.present(snapshot, anchor: anchor) == id)
        #expect(fixture.locations.count == 1)
    }

    @Test func opensBelowRow() async throws {
        let fixture = PresenterFixture()
        var size = CGSize.zero
        fixture.track = { menu in
            size = menu.size
            return false
        }
        _ = await fixture.presenter.present(snapshot, anchor: anchor)
        #expect(fixture.locations == [MenuBarPopupPlacement.menuLocation(size: size, anchor: anchor)])
    }

    @Test func closingWithoutChoiceReturnsNil() async {
        let fixture = PresenterFixture()
        #expect(fixture.presenter.closedAt == nil)
        #expect(await fixture.presenter.present(snapshot, anchor: anchor) == nil)
        #expect(fixture.presenter.closedAt == fixture.time)
    }

    @Test("AppKit may send the action only after tracking has returned")
    func waitsOnceForLateAction() async {
        let fixture = PresenterFixture()
        fixture.track = { menu in
            fixture.beforeNextTurn = { fixture.choose(3, in: menu) }
            return true
        }
        #expect(await fixture.presenter.present(snapshot, anchor: anchor) == 3)
        #expect(fixture.turns == 2)
    }

    @Test func selectionWithoutActionEndsAfterOneMoreTurn() async {
        let fixture = PresenterFixture()
        fixture.track = { _ in true }
        #expect(await fixture.presenter.present(snapshot, anchor: anchor) == nil)
        #expect(fixture.turns == 2)
    }

    @Test func cancelBeforeTrackingNeverOpensMenu() async {
        let fixture = PresenterFixture()
        fixture.beforeNextTurn = { fixture.presenter.cancel() }
        #expect(await fixture.presenter.present(snapshot, anchor: anchor) == nil)
        #expect(fixture.locations.isEmpty)
        #expect(fixture.presenter.closedAt == nil)
    }

    @Test func cancelWhileTrackingDropsChoice() async {
        let fixture = PresenterFixture()
        fixture.track = { menu in
            fixture.presenter.cancel()
            fixture.choose(3, in: menu)
            return true
        }
        #expect(await fixture.presenter.present(snapshot, anchor: anchor) == nil)
    }

    @Test func canPresentAgainAfterCancel() async {
        let fixture = PresenterFixture()
        fixture.presenter.cancel()
        fixture.track = { menu in
            fixture.choose(3, in: menu)
            return true
        }
        #expect(await fixture.presenter.present(snapshot, anchor: anchor) == 3)
        #expect(await fixture.presenter.present(snapshot, anchor: anchor) == 3)
    }
}

/// Replaces the run loop and AppKit's tracking loop. No menu appears on screen.
@MainActor
private final class PresenterFixture {
    let time = ContinuousClock.now
    var track: (NSMenu) -> Bool = { _ in false }
    /// Runs before the next scheduled block, as if it had been queued earlier.
    var beforeNextTurn: (() -> Void)?
    private(set) var turns = 0
    private(set) var locations: [CGPoint] = []
    private(set) lazy var presenter = MenuBarMenuPresenter(
        schedule: { [unowned self] block in
            Task { @MainActor in
                self.turns += 1
                let earlier = self.beforeNextTurn
                self.beforeNextTurn = nil
                earlier?()
                block()
            }
        },
        popUp: { [unowned self] menu, location in
            locations.append(location)
            return track(menu)
        },
        now: { [time] in time }
    )

    func choose(_ id: Int, in menu: NSMenu) {
        guard let item = Self.items(in: menu).first(where: { $0.tag == id }), let action = item.action else {
            Issue.record("No item with an action for entry \(id)")
            return
        }
        #expect(NSApplication.shared.sendAction(action, to: item.target, from: item))
    }

    private static func items(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(items) ?? []) }
    }
}
