import CoreGraphics
import Testing
@testable import AppFeature

/// Anchors use Cocoa coordinates; results use the AX origin at the top left of the main display.
struct MenuBarPopupPlacementTests {
    private let size = CGSize(width: 200, height: 300)

    /// A 1440 x 900 main display with a 25 pt menu bar and the row's bottom edge at y 790.
    private func anchor(
        iconX: CGFloat = 600, row: ClosedRange<CGFloat> = 500...800, offset: CGVector = .zero
    ) -> MenuBarPopupPlacement.Anchor {
        .init(
            icon: CGRect(x: iconX, y: 810, width: 36, height: 36).offsetBy(dx: offset.dx, dy: offset.dy),
            row: CGRect(x: row.lowerBound, y: 790, width: row.upperBound - row.lowerBound, height: 78)
                .offsetBy(dx: offset.dx, dy: offset.dy),
            visible: CGRect(x: 0, y: 0, width: 1440, height: 875).offsetBy(dx: offset.dx, dy: offset.dy),
            primaryMaxY: 900
        )
    }

    @Test func centersBelowRow() {
        // Center 618; top edge 790 - 4 = 786, which is 114 pt below the top of the display.
        #expect(MenuBarPopupPlacement.origin(size: size, anchor: anchor()) == CGPoint(x: 518, y: 114))
    }

    enum Side: CaseIterable { case left, right }

    @Test(arguments: Side.allCases)
    func clampsToVisibleEdges(side: Side) {
        let anchor = side == .left
            ? anchor(iconX: 10, row: 0...300)
            : anchor(iconX: 1390, row: 1140...1440)
        let origin = MenuBarPopupPlacement.origin(size: size, anchor: anchor)
        #expect(origin == CGPoint(x: side == .left ? 0 : 1240, y: 114))
    }

    @Test("Displays above, below and left of the main one", arguments: [
        CGVector(dx: 0, dy: 900), CGVector(dx: 0, dy: -900), CGVector(dx: -1440, dy: 0)
    ])
    func flipsCoordinatesOnOtherDisplays(offset: CGVector) {
        let origin = MenuBarPopupPlacement.origin(size: size, anchor: anchor(offset: offset))
        #expect(origin == CGPoint(x: 518 + offset.dx, y: 114 - offset.dy))
    }

    @Test("A popup that doesn't fit keeps its bottom, or else its top, on screen", arguments: [
        (CGFloat(800), CGFloat(100)), (900, 25)
    ])
    func tallPopupStaysOnScreen(height: CGFloat, expectedY: CGFloat) {
        let origin = MenuBarPopupPlacement.origin(size: CGSize(width: 200, height: height), anchor: anchor())
        #expect(origin == CGPoint(x: 518, y: expectedY))
    }

    @Test("Partly and fully scrolled icons", arguments: [
        // Visible part 500...516, then the nearest row edge.
        (CGFloat(480), CGFloat(508)), (440, 500), (820, 800)
    ])
    func scrolledIconIsClampedToRow(iconX: CGFloat, center: CGFloat) {
        let origin = MenuBarPopupPlacement.origin(size: size, anchor: anchor(iconX: iconX))
        #expect(origin == CGPoint(x: center - 100, y: 114))
    }

    @Test("Menus use Cocoa coordinates on every display", arguments: [
        CGVector.zero, CGVector(dx: 0, dy: 900), CGVector(dx: 0, dy: -900), CGVector(dx: -1440, dy: 0)
    ])
    func menuOpensBelowRow(offset: CGVector) {
        // The top left corner, 4 pt below the row's bottom edge at y 790.
        let location = MenuBarPopupPlacement.menuLocation(size: size, anchor: anchor(offset: offset))
        #expect(location == CGPoint(x: 518 + offset.dx, y: 786 + offset.dy))
    }

    @Test func menuStaysInsideVisibleFrame() {
        let edge = MenuBarPopupPlacement.menuLocation(size: size, anchor: anchor(iconX: 1390, row: 1140...1440))
        #expect(edge == CGPoint(x: 1240, y: 786))
        let tall = MenuBarPopupPlacement.menuLocation(size: CGSize(width: 200, height: 800), anchor: anchor())
        #expect(tall == CGPoint(x: 518, y: 800))
    }

    @Test func retriesAreBounded() {
        let start = CGPoint(x: 10, y: 25)
        let target = CGPoint(x: 518, y: 114)
        var attempts = MenuBarPopupPlacement.Attempts()
        // A correct position neither writes nor uses up an attempt.
        #expect(attempts.next(current: target, target: target, elapsed: .zero) == nil)
        let writes = (1...4).map {
            attempts.next(current: start, target: target, elapsed: .milliseconds(50 * $0))
        }
        #expect(writes == [target, target, target, nil])

        var late = MenuBarPopupPlacement.Attempts()
        #expect(late.next(current: start, target: target, elapsed: .milliseconds(499)) == target)
        #expect(late.next(current: start, target: target, elapsed: .milliseconds(501)) == nil)
    }

    @Test func sizeChangeRecalculatesWithinWindow() {
        var attempts = MenuBarPopupPlacement.Attempts()
        let first = MenuBarPopupPlacement.origin(size: size, anchor: anchor())
        #expect(attempts.next(current: .zero, target: first, elapsed: .milliseconds(50)) == first)
        #expect(attempts.next(current: first, target: first, elapsed: .milliseconds(100)) == nil)

        let resized = MenuBarPopupPlacement.origin(size: CGSize(width: 300, height: 300), anchor: anchor())
        #expect(resized == CGPoint(x: 468, y: 114))
        #expect(attempts.next(current: first, target: resized, elapsed: .milliseconds(200)) == resized)
        #expect(attempts.next(current: first, target: resized, elapsed: .milliseconds(501)) == nil)
    }
}
