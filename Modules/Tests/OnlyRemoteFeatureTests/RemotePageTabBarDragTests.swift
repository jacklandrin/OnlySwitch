import CoreGraphics
import SwiftUI
import Testing
@testable import OnlyRemoteFeature

struct RemotePageTabBarDragTests {
    private let hiddenOffset: CGFloat = 80

    @Test func hiddenWithoutTranslationSitsAtHiddenOffset() {
        #expect(RemotePageTabBarDrag.offset(isRevealed: false, translation: 0, hiddenOffset: hiddenOffset) == hiddenOffset)
    }

    @Test func revealedWithoutTranslationSitsAtZero() {
        #expect(RemotePageTabBarDrag.offset(isRevealed: true, translation: 0, hiddenOffset: hiddenOffset) == 0)
    }

    @Test(arguments: [
        (translation: CGFloat(-30), expected: CGFloat(50)),
        (translation: -80, expected: 0),
        (translation: -200, expected: 0),
    ])
    func leftwardDragWhileHiddenRevealsAndClampsAtZero(translation: CGFloat, expected: CGFloat) {
        #expect(RemotePageTabBarDrag.offset(isRevealed: false, translation: translation, hiddenOffset: hiddenOffset) == expected)
    }

    @Test func rightwardDragWhileHiddenStaysHidden() {
        #expect(RemotePageTabBarDrag.offset(isRevealed: false, translation: 60, hiddenOffset: hiddenOffset) == hiddenOffset)
    }

    @Test(arguments: [
        (translation: CGFloat(30), expected: CGFloat(30)),
        (translation: 80, expected: 80),
        (translation: 300, expected: 80),
        (translation: -40, expected: 0),
    ])
    func dragWhileRevealedHidesAndClampsToRange(translation: CGFloat, expected: CGFloat) {
        #expect(RemotePageTabBarDrag.offset(isRevealed: true, translation: translation, hiddenOffset: hiddenOffset) == expected)
    }

    @Test func negativeHiddenOffsetClampsToZero() {
        #expect(RemotePageTabBarDrag.offset(isRevealed: false, translation: 0, hiddenOffset: -10) == 0)
    }

    @Test(arguments: [
        // Hidden: needs to travel past the halfway point (offset < 40).
        (isRevealed: false, predicted: CGFloat(-20), expected: false),
        (isRevealed: false, predicted: -40, expected: false),
        (isRevealed: false, predicted: -41, expected: true),
        (isRevealed: false, predicted: 30, expected: false),
        // Hidden flick: a short drag whose velocity predicts a long leftward travel reveals.
        (isRevealed: false, predicted: -120, expected: true),
        // Revealed: stays revealed until pushed past halfway.
        (isRevealed: true, predicted: 0, expected: true),
        (isRevealed: true, predicted: 39, expected: true),
        (isRevealed: true, predicted: 40, expected: false),
        (isRevealed: true, predicted: -30, expected: true),
        // Revealed flick: a short drag whose velocity predicts a long rightward travel hides.
        (isRevealed: true, predicted: 150, expected: false),
        // Flick back: dragged past halfway but released moving the other way.
        (isRevealed: true, predicted: 5, expected: true),
    ])
    func shouldRevealFollowsPredictedEndOffset(isRevealed: Bool, predicted: CGFloat, expected: Bool) {
        let result = RemotePageTabBarDrag.shouldReveal(
            isRevealed: isRevealed,
            predictedEndTranslation: predicted,
            hiddenOffset: hiddenOffset
        )
        #expect(result == expected)
    }

    @Test(arguments: [
        (CGSize(width: 2, height: 20), Axis.vertical),
        (CGSize(width: -20, height: 2), Axis.horizontal),
        (CGSize(width: 15, height: -14), Axis.horizontal),
        (CGSize(width: 10, height: 10), Axis.horizontal),
    ])
    func dragLocksToDominantAxis(translation: CGSize, expected: Axis) {
        #expect(RemotePageTabBarDrag.axis(for: translation) == expected)
    }

    @Test(arguments: [
        // Roomy portrait: full 44pt items.
        (available: CGFloat(800), count: 9, expected: CGFloat(44)),
        // 9 items into 312pt: (312 - 12 - 32) / 9 = 29.8 → clamped to the 30pt minimum.
        (available: 312, count: 9, expected: 30),
        // 4 items into 200pt: (200 - 12 - 12) / 4 = 44.
        (available: 200, count: 4, expected: 44),
        // 5 items into 200pt: (200 - 12 - 16) / 5 = 34.4.
        (available: 200, count: 5, expected: 34.4),
        (available: 200, count: 0, expected: 44),
    ])
    func itemHeightShrinksToFitBetweenBounds(available: CGFloat, count: Int, expected: CGFloat) {
        let height = RemotePageTabBarDrag.itemHeight(
            availableHeight: available, count: count, spacing: 4, padding: 6, minimum: 30, maximum: 44
        )
        #expect(abs(height - expected) < 0.001)
    }

    @Test(arguments: [
        // Bar top at 100, padding 6, slot 48 (44 + 4): item 0 spans 106..<154.
        (locationY: CGFloat(110), expected: 0),
        (locationY: 153, expected: 0),
        (locationY: 154, expected: 1),
        (locationY: 300, expected: 4),
        // Above or below the bar clamps to the first / last item.
        (locationY: 20, expected: 0),
        (locationY: 2_000, expected: 8),
    ])
    func scrubIndexFollowsFingerAndClamps(locationY: CGFloat, expected: Int) {
        let index = RemotePageTabBarDrag.scrubIndex(
            locationY: locationY, barMinY: 100, itemHeight: 44, spacing: 4, padding: 6, count: 9
        )
        #expect(index == expected)
    }

    @Test func scrubIndexIsNilWithoutItems() {
        #expect(RemotePageTabBarDrag.scrubIndex(
            locationY: 10, barMinY: 0, itemHeight: 44, spacing: 4, padding: 6, count: 0
        ) == nil)
    }

    @Test func axisStaysUnlockedForTapSizedMovement() {
        #expect(RemotePageTabBarDrag.lockedAxis(current: nil, translation: CGSize(width: 3, height: 5)) == nil)
    }

    @Test func axisLocksOnceMovementPassesThreshold() {
        #expect(RemotePageTabBarDrag.lockedAxis(current: nil, translation: CGSize(width: 1, height: 9)) == .vertical)
        #expect(RemotePageTabBarDrag.lockedAxis(current: nil, translation: CGSize(width: 9, height: 1)) == .horizontal)
    }

    @Test func lockedAxisNeverFlips() {
        // A vertical scrub that later drifts sideways stays a scrub, and vice versa.
        #expect(RemotePageTabBarDrag.lockedAxis(current: .vertical, translation: CGSize(width: 200, height: 0)) == .vertical)
        #expect(RemotePageTabBarDrag.lockedAxis(current: .horizontal, translation: CGSize(width: 0, height: 200)) == .horizontal)
    }

    @Test func tapSelectsItemUnderFinger() {
        let release = RemotePageTabBarDrag.barRelease(
            lockedAxis: nil, releaseIndex: 3, predictedEndTranslation: 0, hiddenOffset: hiddenOffset
        )
        #expect(release == .select(3))
    }

    @Test func verticalScrubSelectsOnReleaseEvenWithRightwardFlick() {
        // Ending drift to the right must not hide the bar once the drag locked vertical.
        let release = RemotePageTabBarDrag.barRelease(
            lockedAxis: .vertical, releaseIndex: 5, predictedEndTranslation: 300, hiddenOffset: hiddenOffset
        )
        #expect(release == .select(5))
    }

    @Test(arguments: [
        (predicted: CGFloat(300), expected: RemotePageTabBarDrag.BarRelease.slide(reveal: false)),
        (predicted: 10, expected: .slide(reveal: true)),
    ])
    func horizontalSlideDecidesRevealIgnoringIndex(predicted: CGFloat, expected: RemotePageTabBarDrag.BarRelease) {
        let release = RemotePageTabBarDrag.barRelease(
            lockedAxis: .horizontal, releaseIndex: 2, predictedEndTranslation: predicted, hiddenOffset: hiddenOffset
        )
        #expect(release == expected)
    }

    @Test func releaseWithoutItemDoesNothing() {
        let release = RemotePageTabBarDrag.barRelease(
            lockedAxis: .vertical, releaseIndex: nil, predictedEndTranslation: 0, hiddenOffset: hiddenOffset
        )
        #expect(release == .none)
    }
}
