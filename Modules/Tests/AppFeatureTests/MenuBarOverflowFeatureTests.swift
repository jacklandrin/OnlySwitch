import ComposableArchitecture
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct MenuBarOverflowFeatureTests {
    private let item = MenuBarRowItem(bundle: "com.example.app", key: "menu", pid: 42, name: "Example", display: 1)

    @Test func panelWidthFitsEachIconAndItsSpacing() {
        typealias Row = MenuBarOverflowView
        #expect(Row.panelWidth(iconWidths: [26], collapsed: true, maximum: 1440) == 118)
        #expect(Row.panelWidth(iconWidths: [26, 26], collapsed: true, maximum: 1440) == 152)
        #expect(Row.panelWidth(iconWidths: [26, 80], collapsed: true, maximum: 1440) == 206)
    }

    @Test func emptyPanelReservesRoomForItsMessage() {
        #expect(MenuBarOverflowView.panelWidth(iconWidths: [], collapsed: true, maximum: 1440) == 360)
        #expect(MenuBarOverflowView.panelWidth(iconWidths: [], collapsed: false, maximum: 1440) == 320)
    }

    @Test func panelWidthNeverExceedsAvailableSpace() {
        typealias Row = MenuBarOverflowView
        #expect(Row.panelWidth(iconWidths: [26, 80], collapsed: true, maximum: 200) == 200)
        #expect(Row.panelWidth(iconWidths: [], collapsed: true, maximum: 200) == 200)
        #expect(Row.panelWidth(iconWidths: [], collapsed: false, maximum: 200) == 200)
    }

    @Test func editorReservesRoomForControls() {
        typealias Row = MenuBarOverflowView
        #expect(Row.panelWidth(
            iconWidths: [26, 26], collapsed: true, maximum: 1440, canEdit: true, editing: true
        ) == 302)
    }

    @Test func panelStaysOnMarkerDisplayEvenWithWideSpacer() {
        let visible = CGRect(x: -1440, y: 120, width: 1440, height: 900)
        let size = CGSize(width: 350, height: 78)
        for marker in [
            CGRect(x: -1440, y: 1020, width: 24, height: 24),
            CGRect(x: -10_020, y: 1020, width: 10_000, height: 24)
        ] {
            let frame = MenuBarOverflowPanel.frame(size: size, marker: marker, visible: visible)
            #expect(visible.contains(frame))
            #expect(frame.maxY < marker.minY)
            #expect(frame.minX == (marker.width > 24 ? -350 : -1440))
        }
    }

    @Test func outsideMonitorLeavesDividerClicksToTheButton() {
        let marker = CGRect(x: 120, y: 980, width: 24, height: 24)
        #expect(MenuBarOverflowPanel.hitsDivider(CGPoint(x: 132, y: 992), marker: marker))
        #expect(!MenuBarOverflowPanel.hitsDivider(CGPoint(x: 155, y: 992), marker: marker))
        #expect(!MenuBarOverflowPanel.hitsDivider(CGPoint(x: 132, y: 970), marker: marker))
    }

    @Test("Only clicks outside the divider and the popup dismiss the row")
    func outsideClickRouting() {
        let marker = CGRect(x: 120, y: 980, width: 24, height: 24)
        let divider = CGPoint(x: 132, y: 992)
        let elsewhere = CGPoint(x: 400, y: 500)
        typealias Panel = MenuBarOverflowPanel
        #expect(Panel.dismisses(clickAt: divider, marker: marker, inPopup: false) == false)
        #expect(Panel.dismisses(clickAt: elsewhere, marker: marker, inPopup: true) == false)
        #expect(Panel.dismisses(clickAt: elsewhere, marker: marker, inPopup: false))
        #expect(Panel.dismisses(clickAt: divider, marker: nil, inPopup: false))
    }

    @Test("During a legacy reveal the old spacer area no longer counts as the divider")
    func legacyRevealUsesLiveMarker() {
        let collapsed = CGRect(x: -9_880, y: 980, width: 10_000, height: 24)
        let live = CGRect(x: 96, y: 980, width: 24, height: 24)
        let point = CGPoint(x: 50, y: 992)
        #expect(MenuBarOverflowPanel.dismisses(clickAt: point, marker: collapsed, inPopup: false) == false)
        #expect(MenuBarOverflowPanel.dismisses(clickAt: point, marker: live, inPopup: false))
    }

    @Test func dismissDoesNotExpand() async {
        let store = TestStore(initialState: MenuBarOverflowFeature.State(presented: true)) {
            MenuBarOverflowFeature()
        }
        await store.send(.dismiss) {
            $0.presented = false
            $0.outcome = .dismissed
        }
        await store.finish()
    }

    @Test func selectionKeepsRowPresented() async {
        let store = TestStore(initialState: MenuBarOverflowFeature.State(presented: true, items: [item])) {
            MenuBarOverflowFeature()
        }
        await store.send(.select(item)) {
            $0.outcome = .selected(item)
        }
        #expect(store.state.presented)
        // The row stays usable for further clicks.
        await store.send(.select(item))
        #expect(store.state.outcome == .selected(item))
    }

    @Test func secondaryClickKeepsRowPresented() async {
        let store = TestStore(initialState: MenuBarOverflowFeature.State(presented: true, items: [item])) {
            MenuBarOverflowFeature()
        }
        await store.send(.showMenu(item)) {
            $0.outcome = .menuRequested(item)
        }
        #expect(store.state.presented)
        await store.send(.select(item)) {
            $0.outcome = .selected(item)
        }
    }

    @Test func laterActionClearsEarlierOutcome() async {
        // Editing needs two items whose positions can be saved.
        var item = self.item
        item.isOnlyExtra = true
        let other = MenuBarRowItem(
            bundle: "com.example.other", key: "menu", pid: 43, name: "Other", display: 1, isOnlyExtra: true
        )
        let store = TestStore(initialState: MenuBarOverflowFeature.State(presented: true, items: [item, other])) {
            MenuBarOverflowFeature()
        }
        await store.send(.select(item)) {
            $0.outcome = .selected(item)
        }
        await store.send(.beginEditing) {
            $0.outcome = nil
            $0.editing = true
        }
    }

    @Test func rejectedSelectionClearsEarlierOutcome() async {
        let unknown = MenuBarRowItem(bundle: "com.example.other", key: "menu", pid: 43, name: "Other", display: 1)
        let store = TestStore(initialState: MenuBarOverflowFeature.State(presented: true, items: [item])) {
            MenuBarOverflowFeature()
        }
        await store.send(.select(item)) {
            $0.outcome = .selected(item)
        }
        await store.send(.select(unknown)) {
            $0.outcome = nil
        }
    }

    @Test func finalOutcomeSurvivesLaterInput() async {
        let store = TestStore(initialState: MenuBarOverflowFeature.State(presented: true, items: [item])) {
            MenuBarOverflowFeature()
        }
        await store.send(.dismiss) {
            $0.presented = false
            $0.outcome = .dismissed
        }
        await store.send(.select(item))
        await store.send(.expand)
    }

    @Test func onlyDismissAndExpandAreFinal() {
        typealias Outcome = MenuBarOverflowFeature.Outcome
        #expect(Outcome.dismissed.isFinal)
        #expect(Outcome.expanded.isFinal)
        #expect(Outcome.selected(item).isFinal == false)
        #expect(Outcome.menuRequested(item).isFinal == false)
    }

    @Test func changesLayoutWithoutActivatingItemsAndRestoresSystemOrder() async {
        var first = item
        first.isOnlyExtra = true
        let second = MenuBarRowItem(
            bundle: "com.example.other", key: "id:status", pid: 43, name: "Other", display: 1
        )
        let session = UUID()
        let store = TestStore(initialState: MenuBarOverflowFeature.State()) {
            MenuBarOverflowFeature()
        }
        await store.send(.open(session, [first, second])) {
            $0 = .init(presented: true, items: [first, second], session: session)
        }
        await store.send(.move(first, 1))
        await store.send(.beginEditing) { $0.editing = true }
        await store.send(.select(first))
        await store.send(.showMenu(first))
        await store.send(.move(first, 1)) {
            $0.savedOrder = [
                .init(bundle: second.bundle, key: second.key),
                .init(bundle: first.bundle, key: "single")
            ]
        }
        #expect(store.state.orderedItems == [second, first])
        await store.send(.finishEditing) { $0.editing = false }
        await store.send(.beginEditing) { $0.editing = true }
        await store.send(.resetLayout) { $0.savedOrder = [] }
        #expect(store.state.orderedItems == [first, second])
    }

    @Test func staleCompletionDoesNotCloseNewPresentation() async {
        let first = UUID()
        let next = UUID()
        let store = TestStore(initialState: MenuBarOverflowFeature.State()) {
            MenuBarOverflowFeature()
        }
        await store.send(.open(first, [item])) {
            $0 = .init(presented: true, items: [item], session: first)
        }
        await store.send(.select(item)) {
            $0.outcome = .selected(item)
        }
        await store.send(.open(next, [])) {
            $0 = .init(presented: true, session: next)
        }
        await store.send(.end(first))
        await store.send(.select(item))
        await store.send(.expand) {
            $0.presented = false
            $0.outcome = .expanded
        }
    }
}
