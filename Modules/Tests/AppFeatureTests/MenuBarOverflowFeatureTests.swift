import ComposableArchitecture
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct MenuBarOverflowFeatureTests {
    private let item = MenuBarRowItem(bundle: "com.example.app", key: "menu", pid: 42, name: "Example", display: 1)

    @Test func panelWidthFitsEachIconAndItsSpacing() {
        typealias Row = MenuBarOverflowView
        #expect(Row.panelWidth(iconWidths: [26], collapsed: true, maximum: 1440) == 120)
        #expect(Row.panelWidth(iconWidths: [26, 26], collapsed: true, maximum: 1440) == 162)
        #expect(Row.panelWidth(iconWidths: [26, 80], collapsed: true, maximum: 1440) == 216)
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
        ) == 312)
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

    @Test func selectionClosesOnceAndIgnoresRepeatedInput() async {
        let store = TestStore(initialState: MenuBarOverflowFeature.State(presented: true, items: [item])) {
            MenuBarOverflowFeature()
        }
        await store.send(.select(item)) {
            $0.presented = false
            $0.outcome = .selected(item)
        }
        await store.send(.select(item))
        await store.send(.expand)
        await store.send(.dismiss)
    }

    @Test func secondaryClickRequestsMenuWithoutPrimarySelection() async {
        let store = TestStore(initialState: MenuBarOverflowFeature.State(presented: true, items: [item])) {
            MenuBarOverflowFeature()
        }
        await store.send(.showMenu(item)) {
            $0.presented = false
            $0.outcome = .menuRequested(item)
        }
        await store.send(.select(item))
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
            $0.presented = false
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
