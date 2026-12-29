import CoreGraphics
import Foundation
import Testing
@testable import AppFeature

/// All frames use Core Graphics coordinates, with the origin at the top left of the main display.
struct MenuBarPopupTrackerTests {
    private static let owner: pid_t = 42
    private let screen = FakeScreen()
    private let tracker: MenuBarPopupTracker
    private let popup = MenuBarPopupWindow(
        id: 10, pid: owner, layer: 25, frame: CGRect(x: 100, y: 30, width: 200, height: 300)
    )
    private let inside = CGPoint(x: 150, y: 100)

    init() {
        tracker = MenuBarPopupTracker(
            owners: [Self.owner],
            menuBars: [CGRect(x: 0, y: 0, width: 1440, height: 25)],
            windows: { [screen] in screen.windows },
            now: { [screen] in screen.time }
        )
    }

    // MARK: Windows

    @Test func onlyNewWindowsOfOwnerArePopups() {
        let foreign = MenuBarPopupWindow(id: 11, pid: 7, layer: 25, frame: popup.frame)
        let existing = MenuBarPopupWindow(id: 9, pid: Self.owner, layer: 25, frame: popup.frame)
        screen.windows = [existing]
        #expect(tracker.beginPress())
        #expect(tracker.sample() == false)
        screen.windows = [foreign, existing]
        #expect(tracker.sample() == false)
        #expect(tracker.contains(inside) == false)
        screen.windows = [foreign, popup, existing]
        #expect(tracker.sample() == true)
        #expect(tracker.contains(inside))
        #expect(tracker.contains(CGPoint(x: 600, y: 100)) == false)
    }

    @Test("Only windows entirely inside the menu bar are status items")
    func statusItemStripIsNotAPopup() {
        #expect(tracker.beginPress())
        screen.windows = [.init(
            id: 12, pid: Self.owner, layer: 25, frame: CGRect(x: 100, y: 0, width: 30, height: 25)
        )]
        #expect(tracker.sample() == false)
        #expect(tracker.contains(CGPoint(x: 110, y: 10)) == false)
        // A native menu's shadow margin reaches into the menu bar and above the screen.
        screen.windows = [.init(
            id: 13, pid: Self.owner, layer: 101, frame: CGRect(x: 80, y: -6, width: 240, height: 340)
        )]
        #expect(tracker.sample() == true)
        #expect(tracker.contains(inside))
    }

    @Test func ordinaryWindowNeedsApproval() {
        #expect(tracker.beginPress())
        screen.windows = [.init(id: 14, pid: Self.owner, layer: 0, frame: popup.frame)]
        #expect(tracker.sample() == false)
        #expect(tracker.contains(inside) == false)
        tracker.approve(14)
        #expect(tracker.sample() == true)
        #expect(tracker.contains(inside))
    }

    @Test func secondPressRecapturesBaseline() {
        #expect(tracker.beginPress())
        screen.windows = [popup]
        #expect(tracker.sample() == true)
        #expect(tracker.beginPress())
        #expect(tracker.sample() == false)
        #expect(tracker.contains(inside) == false)
    }

    @Test func submenuContainsClick() {
        #expect(tracker.beginPress())
        screen.windows = [popup]
        #expect(tracker.sample() == true)
        let point = CGPoint(x: 400, y: 100)
        #expect(tracker.contains(point) == false)
        // Opened since the last sample, so only the live list has it.
        screen.windows = [
            .init(id: 15, pid: Self.owner, layer: 101, frame: CGRect(x: 300, y: 60, width: 200, height: 200)), popup
        ]
        #expect(tracker.contains(point))
    }

    @Test("A click that closed the popup still belongs to it for 150 ms after the poll that noticed",
          arguments: [(199, true), (201, false)])
    func clickJustAfterPopupClosedStillBelongsToIt(milliseconds: Int, belongs: Bool) {
        #expect(tracker.beginPress())
        screen.windows = [popup]
        #expect(tracker.sample() == true)
        screen.windows = []
        // A poll that already saw the popup closed must not discard the earlier sample.
        screen.advance(.milliseconds(50))
        #expect(tracker.sample() == false)
        screen.advance(.milliseconds(milliseconds - 50))
        #expect(tracker.contains(inside) == belongs)
        #expect(tracker.contains(CGPoint(x: 600, y: 100)) == false)
        #expect(tracker.wasOpen(within: .milliseconds(150)) == belongs)
    }

    @Test("Slow polling doesn't turn the closing click into an outside or repeated click", arguments: [false, true])
    func closingClickBetweenSlowPolls(pollSawItClosed: Bool) {
        #expect(tracker.beginPress())
        screen.windows = [popup]
        #expect(tracker.sample() == true)
        screen.windows = []
        screen.advance(.milliseconds(220))
        if pollSawItClosed {
            #expect(tracker.sample() == false)
            screen.advance(.milliseconds(10))
        }
        #expect(tracker.contains(inside))
        #expect(tracker.wasOpen(within: .milliseconds(150)))
    }

    @Test func staleOpenSampleExpiresWithoutPolling() {
        #expect(tracker.beginPress())
        screen.windows = [popup]
        #expect(tracker.sample() == true)
        screen.windows = []
        screen.advance(.milliseconds(501))
        #expect(tracker.contains(inside) == false)
        #expect(tracker.sample() == false)
        #expect(tracker.wasOpen(within: .milliseconds(150)) == false)
    }

    @Test func menuShadowDoesNotClaimMenuBarClicks() {
        #expect(tracker.beginPress())
        screen.windows = [.init(
            id: 17, pid: Self.owner, layer: 101, frame: CGRect(x: 80, y: -6, width: 240, height: 340)
        )]
        #expect(tracker.sample() == true)
        #expect(tracker.contains(CGPoint(x: 150, y: 10)) == false)
        #expect(tracker.contains(inside))
    }

    @Test("A replaced click is remembered only while its popup is open or may still open")
    func mayBeOpenFollowsPopup() {
        #expect(tracker.mayBeOpen == false, "Never pressed")
        #expect(tracker.beginPress())
        tracker.abandon()
        #expect(tracker.mayBeOpen)
        screen.advance(.milliseconds(600))
        #expect(tracker.mayBeOpen == false)
        screen.windows = [popup]
        #expect(tracker.mayBeOpen)
        screen.windows = []
        #expect(tracker.mayBeOpen == false)
    }

    @Test func overlayAbovePopupDoesNotCauseDismissal() {
        let overlay = MenuBarPopupWindow(
            id: 16, pid: 7, layer: 2_000, frame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        )
        screen.windows = [overlay]
        #expect(tracker.beginPress())
        screen.windows = [overlay, popup]
        #expect(tracker.contains(inside))
        #expect(tracker.contains(CGPoint(x: 600, y: 100)) == false)
    }

    @Test func abandonedTrackerRefusesPress() {
        #expect(tracker.refusedPress == false)
        tracker.abandon()
        #expect(tracker.refusedPress == false, "Nothing has tried to press yet")
        #expect(tracker.beginPress() == false)
        #expect(tracker.refusedPress)
    }

    @Test func unreadableWindowListIsUnknown() {
        #expect(tracker.beginPress())
        screen.windows = nil
        #expect(tracker.sample() == nil)
        // Without a baseline every window would look new, so the state stays unknown.
        #expect(tracker.beginPress())
        screen.windows = [popup]
        #expect(tracker.sample() == nil)
        #expect(tracker.contains(inside) == false)
    }

    // MARK: Lifecycle

    @Test func popoverOnlyAppOpensAndCloses() {
        var lifecycle = MenuBarPopupLifecycle()
        let results = [false, true, true, false].map { lifecycle.finished(ax: false, popup: $0) }
        #expect(results == [false, false, false, true])
    }

    @Test("Closing waits for both signals, in either order", arguments: [true, false])
    func closeRequiresEverySignalThatOpened(axClosesFirst: Bool) {
        var lifecycle = MenuBarPopupLifecycle()
        let results = [
            lifecycle.finished(ax: true, popup: true),
            lifecycle.finished(ax: !axClosesFirst, popup: axClosesFirst),
            lifecycle.finished(ax: false, popup: false)
        ]
        #expect(results == [false, false, true])
    }

    @Test func unknownNeverCountsAsClosed() {
        var popup = MenuBarPopupLifecycle()
        let popupResults = [true, nil, false].map { popup.finished(ax: nil, popup: $0) }
        #expect(popupResults == [false, false, true])
        var menu = MenuBarPopupLifecycle()
        let menuResults = [true, nil, false].map { menu.finished(ax: $0, popup: nil) }
        #expect(menuResults == [false, false, true])
    }

    // MARK: Repeated clicks

    struct RepeatCase: Sendable {
        let sameTarget: Bool
        let pending: Bool
        let open: Bool
        let expected: MenuBarRepeatClick
    }

    @Test(arguments: [
        RepeatCase(sameTarget: false, pending: false, open: false, expected: .activate),
        RepeatCase(sameTarget: false, pending: true, open: false, expected: .activate),
        RepeatCase(sameTarget: false, pending: false, open: true, expected: .activate),
        RepeatCase(sameTarget: true, pending: true, open: false, expected: .ignore),
        RepeatCase(sameTarget: true, pending: true, open: true, expected: .ignore),
        RepeatCase(sameTarget: true, pending: false, open: true, expected: .closePopup),
        RepeatCase(sameTarget: true, pending: false, open: false, expected: .activate)
    ])
    func repeatClick(_ value: RepeatCase) {
        #expect(MenuBarRepeatClick.resolve(
            sameTarget: value.sameTarget, pending: value.pending, openAtMouseDown: value.open
        ) == value.expected)
    }

    @Test("The click that closed a rebuilt menu doesn't reopen it", arguments: [
        (true, MenuBarRepeatClick.ignore), (false, .activate)
    ])
    func clickClosingRebuiltMenu(sameTarget: Bool, expected: MenuBarRepeatClick) {
        #expect(MenuBarRepeatClick.resolve(
            sameTarget: sameTarget, pending: false, openAtMouseDown: false, menuJustClosed: true
        ) == expected)
    }

    @Test("A rebuilt menu counts as just closed for 150 ms", arguments: [(0, true), (150, true), (151, false)])
    func menuJustClosedExpires(milliseconds: Int, expected: Bool) {
        let closed = ContinuousClock.now
        let mouseDown = closed + .milliseconds(milliseconds)
        #expect(MenuBarRepeatClick.menuJustClosed(closedAt: closed, mouseDownAt: mouseDown) == expected)
        #expect(MenuBarRepeatClick.menuJustClosed(closedAt: nil, mouseDownAt: mouseDown) == false)
    }

    @Test("A press stays pending until its popup appears or 500 ms pass", arguments: [false, true])
    func pendingUntilPopupOrHalfSecond(popupAppears: Bool) {
        #expect(tracker.isPending, "Not pressed yet")
        #expect(tracker.beginPress())
        screen.advance(.milliseconds(499))
        #expect(tracker.sample() == false)
        #expect(tracker.isPending)
        if popupAppears {
            screen.windows = [popup]
            #expect(tracker.sample() == true)
        } else {
            screen.advance(.milliseconds(2))
        }
        #expect(tracker.isPending == false)
    }
}

/// Only used from the test's own synchronous calls.
private final class FakeScreen: @unchecked Sendable {
    var windows: [MenuBarPopupWindow]? = []
    private(set) var time = ContinuousClock.now

    func advance(_ duration: Duration) { time += duration }
}
