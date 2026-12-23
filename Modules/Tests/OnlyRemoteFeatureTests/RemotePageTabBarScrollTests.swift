import CoreGraphics
import Testing
@testable import OnlyRemoteFeature

struct RemotePageTabBarScrollTests {
    private static let spacing: CGFloat = 4
    private static let padding: CGFloat = 6
    private static let minimumItemHeight: CGFloat = 30
    private static let maximumItemHeight: CGFloat = 44
    private static let slot = maximumItemHeight + spacing

    private let barMinY: CGFloat = 100
    /// iPhone landscape: 10 items need 348pt even at 30pt each, so they stay 44pt (488pt in total) and
    /// scroll by up to 188pt. On screen the viewport spans 100...400, its edge zones 100...140 and 360...400.
    private let landscape = Self.makeScroll(availableHeight: 300, count: 10)
    /// An offset away from both ends, so the bar can scroll either way.
    private let middleOffset: CGFloat = 90

    private static func makeScroll(availableHeight: CGFloat, count: Int) -> RemotePageTabBarScroll {
        RemotePageTabBarScroll(
            availableHeight: availableHeight,
            count: count,
            spacing: spacing,
            padding: padding,
            minimumItemHeight: minimumItemHeight,
            maximumItemHeight: maximumItemHeight
        )
    }

    private func isClose(_ lhs: CGFloat, _ rhs: CGFloat) -> Bool {
        abs(lhs - rhs) < 0.001
    }

    // MARK: - Sizing

    @Test(arguments: [
        // Roomy portrait: full 44pt items.
        (available: CGFloat(800), count: 9, itemHeight: CGFloat(44), contentHeight: CGFloat(440)),
        // Mild shrink: (400 - 12 - 36) / 10 = 35.2.
        (available: 400, count: 10, itemHeight: 35.2, contentHeight: 400),
        // Exact fit at the minimum: 10 * 30 + 36 + 12 = 348.
        (available: 348, count: 10, itemHeight: 30, contentHeight: 348),
    ])
    func fittingItemsKeepPreviousSizing(
        available: CGFloat, count: Int, itemHeight: CGFloat, contentHeight: CGFloat
    ) {
        let scroll = Self.makeScroll(availableHeight: available, count: count)
        let previousItemHeight = RemotePageTabBarDrag.itemHeight(
            availableHeight: available,
            count: count,
            spacing: Self.spacing,
            padding: Self.padding,
            minimum: Self.minimumItemHeight,
            maximum: Self.maximumItemHeight
        )
        #expect(isClose(scroll.itemHeight, itemHeight))
        #expect(isClose(scroll.itemHeight, previousItemHeight))
        #expect(isClose(scroll.contentHeight, contentHeight))
        #expect(isClose(scroll.viewportHeight, contentHeight))
        #expect(scroll.isScrollable == false)
        #expect(scroll.maximumOffset == 0)
    }

    @Test func overflowingItemsUseMaximumHeightAndScroll() {
        #expect(landscape.itemHeight == 44)
        #expect(landscape.contentHeight == 488)
        #expect(landscape.viewportHeight == 300)
        #expect(landscape.isScrollable)
        #expect(landscape.maximumOffset == 188)
    }

    @Test(arguments: [
        // Less than half a point short of the 348pt minimum fit is rounding, not overflow.
        (available: CGFloat(347.7), itemHeight: CGFloat(30), isScrollable: false),
        (available: 347, itemHeight: 44, isScrollable: true),
    ])
    func scrollingStartsJustBelowTheMinimumFit(available: CGFloat, itemHeight: CGFloat, isScrollable: Bool) {
        let scroll = Self.makeScroll(availableHeight: available, count: 10)
        #expect(isClose(scroll.itemHeight, itemHeight))
        #expect(scroll.isScrollable == isScrollable)
        #expect((scroll.maximumOffset > 0) == isScrollable)
    }

    @Test func noItemsLeavesOnlyPadding() {
        let scroll = Self.makeScroll(availableHeight: 300, count: 0)
        #expect(scroll.itemHeight == 44)
        #expect(scroll.contentHeight == 12)
        #expect(scroll.isScrollable == false)
        #expect(scroll.itemIndex(locationY: 105, barMinY: barMinY, offset: 0) == nil)
        #expect(scroll.offset(revealing: 0, from: 50) == 0)
    }

    @Test(arguments: [CGFloat(0), -50])
    func missingHeightGivesEmptyViewportAndFiniteResults(available: CGFloat) {
        let scroll = Self.makeScroll(availableHeight: available, count: 10)
        #expect(scroll.viewportHeight == 0)
        #expect(scroll.contentHeight == 488)
        #expect(scroll.maximumOffset == 488)

        // The edge zones have no height here, so the ramp must not divide by zero.
        let velocity = scroll.autoScrollVelocity(
            locationY: barMinY, barMinY: barMinY, offset: middleOffset, translationY: 10, hasLeftEdgeZone: true
        )
        #expect(velocity.isFinite)
        #expect(abs(velocity) <= RemotePageTabBarScroll.maximumVelocity)
    }

    // MARK: - Offset

    @Test(arguments: [
        (offset: CGFloat(-20), expected: CGFloat(0)),
        (offset: 90, expected: 90),
        (offset: 500, expected: 188),
    ])
    func offsetClampsToScrollRange(offset: CGFloat, expected: CGFloat) {
        #expect(landscape.clampedOffset(offset) == expected)
    }

    @Test func rotatingToAFittingHeightResetsTheOffset() {
        let portrait = Self.makeScroll(availableHeight: 800, count: 10)
        #expect(portrait.clampedOffset(landscape.maximumOffset) == 0)
        #expect(portrait.offset(revealing: 9, from: landscape.maximumOffset) == 0)
    }

    @Test(arguments: 0..<10, [CGFloat(0), 188])
    func everyItemCanBeRevealedAndHit(index: Int, start: CGFloat) {
        let offset = landscape.offset(revealing: index, from: start)
        let top = Self.padding + CGFloat(index) * Self.slot - offset
        let bottom = top + Self.maximumItemHeight
        #expect(offset >= 0)
        #expect(offset <= landscape.maximumOffset)
        #expect(top >= 0)
        #expect(bottom <= landscape.viewportHeight)

        let centre = barMinY + (top + bottom) / 2
        #expect(landscape.itemIndex(locationY: centre, barMinY: barMinY, offset: offset) == index)
    }

    // Item `n` spans 6 + 48n ... 50 + 48n; half a neighbouring slot is 24pt.
    @Test(arguments: [
        // Already visible with both neighbours peeking.
        (index: 5, current: CGFloat(90), expected: CGFloat(90)),
        // Below: 434 + 24 - 300.
        (index: 8, current: 0, expected: 158),
        // Fully visible, but the next item doesn't peek yet: 290 + 24 - 300.
        (index: 5, current: 0, expected: 14),
        // Above: 150 - 24.
        (index: 3, current: 188, expected: 126),
        // An out-of-range offset is clamped first.
        (index: 2, current: -50, expected: 0),
        // Invalid indices only clamp.
        (index: -1, current: 50, expected: 50),
        (index: 10, current: 500, expected: 188),
    ])
    func revealScrollsMinimallyWithNeighbourPeeking(index: Int, current: CGFloat, expected: CGFloat) {
        #expect(landscape.offset(revealing: index, from: current) == expected)
    }

    // MARK: - Hit testing

    @Test(arguments: [
        // Bar top at 100, padding 6, slot 48: item 0 spans 106..<154 when not scrolled.
        (locationY: CGFloat(153), offset: CGFloat(0), expected: 0),
        (locationY: 154, offset: 0, expected: 1),
        (locationY: 154, offset: 96, expected: 3),
        // Past the edges the finger picks the item at that edge, not the first / last one off screen.
        (locationY: 2_000, offset: 0, expected: 6),
        (locationY: -50, offset: 188, expected: 3),
        // At the scroll ends the edges do reach the first / last item.
        (locationY: -50, offset: 0, expected: 0),
        (locationY: 2_000, offset: 188, expected: 9),
    ])
    func itemIndexAddsOffsetWithinViewport(locationY: CGFloat, offset: CGFloat, expected: Int) {
        #expect(landscape.itemIndex(locationY: locationY, barMinY: barMinY, offset: offset) == expected)
    }

    @Test(arguments: [CGFloat(20), 110, 154, 300, 2_000])
    func fittingBarHitTestsLikePreviousScrub(locationY: CGFloat) {
        let portrait = Self.makeScroll(availableHeight: 800, count: 9)
        let previousIndex = RemotePageTabBarDrag.scrubIndex(
            locationY: locationY,
            barMinY: barMinY,
            itemHeight: Self.maximumItemHeight,
            spacing: Self.spacing,
            padding: Self.padding,
            count: 9
        )
        #expect(portrait.itemIndex(locationY: locationY, barMinY: barMinY, offset: 0) == previousIndex)
    }

    // MARK: - Auto-scroll

    @Test(arguments: [
        (locationY: CGFloat(50), expected: CGFloat(-240)),
        (locationY: 100, expected: -240),
        (locationY: 120, expected: -120),
        (locationY: 130, expected: -60),
        (locationY: 140, expected: 0),
        (locationY: 250, expected: 0),
        (locationY: 360, expected: 0),
        (locationY: 370, expected: 60),
        (locationY: 380, expected: 120),
        (locationY: 400, expected: 240),
        (locationY: 500, expected: 240),
    ])
    func velocityRampsTowardTheNearestEdge(locationY: CGFloat, expected: CGFloat) {
        let velocity = landscape.autoScrollVelocity(
            locationY: locationY, barMinY: barMinY, offset: middleOffset, translationY: 0, hasLeftEdgeZone: true
        )
        #expect(isClose(velocity, expected))
    }

    @Test(arguments: [
        // Stops at the end it is heading for, but can still leave it.
        (locationY: CGFloat(100), offset: CGFloat(0), expected: CGFloat(0)),
        (locationY: 400, offset: 0, expected: 240),
        (locationY: 400, offset: 188, expected: 0),
        (locationY: 100, offset: 188, expected: -240),
    ])
    func velocityStopsAtTheScrollEnds(locationY: CGFloat, offset: CGFloat, expected: CGFloat) {
        let velocity = landscape.autoScrollVelocity(
            locationY: locationY, barMinY: barMinY, offset: offset, translationY: 0, hasLeftEdgeZone: true
        )
        #expect(isClose(velocity, expected))
    }

    @Test(arguments: [
        (locationY: CGFloat(380), translationY: CGFloat(-10), hasLeft: false, expected: CGFloat(0)),
        (locationY: 380, translationY: 0, hasLeft: false, expected: 0),
        (locationY: 380, translationY: 10, hasLeft: false, expected: 120),
        (locationY: 120, translationY: 10, hasLeft: false, expected: 0),
        (locationY: 120, translationY: -10, hasLeft: false, expected: -120),
        // Once the finger has left the zone, coming back scrolls whatever the total translation is.
        (locationY: 380, translationY: -10, hasLeft: true, expected: 120),
        (locationY: 120, translationY: 10, hasLeft: true, expected: -120),
    ])
    func scrubStartingInZoneOnlyScrollsTowardThatEdge(
        locationY: CGFloat, translationY: CGFloat, hasLeft: Bool, expected: CGFloat
    ) {
        let velocity = landscape.autoScrollVelocity(
            locationY: locationY,
            barMinY: barMinY,
            offset: middleOffset,
            translationY: translationY,
            hasLeftEdgeZone: hasLeft
        )
        #expect(isClose(velocity, expected))
    }

    @Test(arguments: [CGFloat(100), 540])
    func fittingBarNeverAutoScrolls(locationY: CGFloat) {
        let portrait = Self.makeScroll(availableHeight: 800, count: 9)
        let velocity = portrait.autoScrollVelocity(
            locationY: locationY, barMinY: barMinY, offset: 0, translationY: 0, hasLeftEdgeZone: true
        )
        #expect(velocity == 0)
    }

    @Test(arguments: [
        (locationY: CGFloat(50), expected: true),
        (locationY: 139, expected: true),
        (locationY: 141, expected: false),
        (locationY: 359, expected: false),
        (locationY: 361, expected: true),
        (locationY: 500, expected: true),
    ])
    func edgeZonesCoverBothEndsAndBeyond(locationY: CGFloat, expected: Bool) {
        #expect(landscape.isInEdgeZone(locationY: locationY, barMinY: barMinY) == expected)
    }

    @Test(arguments: [
        // A 60pt viewport (100...160) limits each zone to 20pt, leaving a neutral middle third.
        (locationY: CGFloat(110), velocity: CGFloat(-120), isInZone: true),
        (locationY: 130, velocity: 0, isInZone: false),
        (locationY: 150, velocity: 120, isInZone: true),
    ])
    func tinyViewportLimitsZonesToAThird(locationY: CGFloat, velocity: CGFloat, isInZone: Bool) {
        let tiny = Self.makeScroll(availableHeight: 60, count: 10)
        let result = tiny.autoScrollVelocity(
            locationY: locationY, barMinY: barMinY, offset: middleOffset, translationY: 0, hasLeftEdgeZone: true
        )
        #expect(isClose(result, velocity))
        #expect(tiny.isInEdgeZone(locationY: locationY, barMinY: barMinY) == isInZone)
    }
}
