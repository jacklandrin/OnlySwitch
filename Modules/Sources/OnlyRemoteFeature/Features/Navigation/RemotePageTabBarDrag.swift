import CoreGraphics
import SwiftUI

/// Pure geometry for dragging the right-edge page tab bar in and out of view and scrubbing its items.
/// Offsets are measured from the revealed position: 0 is fully shown, `hiddenOffset` fully hidden.
struct RemotePageTabBarDrag {
    static func offset(isRevealed: Bool, translation: CGFloat, hiddenOffset: CGFloat) -> CGFloat {
        let upper = max(0, hiddenOffset)
        let proposed = isRevealed ? translation : upper + translation
        return min(max(proposed, 0), upper)
    }

    static func shouldReveal(
        isRevealed: Bool,
        predictedEndTranslation: CGFloat,
        hiddenOffset: CGFloat
    ) -> Bool {
        let finalOffset = offset(
            isRevealed: isRevealed,
            translation: predictedEndTranslation,
            hiddenOffset: hiddenOffset
        )
        return finalOffset < hiddenOffset / 2
    }

    /// Movement below this is a tap; at or above it a drag on the revealed bar locks to an axis.
    static let axisLockThreshold: CGFloat = 8

    /// The axis a drag on the revealed bar locks to: vertical scrubs items, horizontal slides the bar.
    static func axis(for translation: CGSize) -> Axis {
        abs(translation.height) > abs(translation.width) ? .vertical : .horizontal
    }

    /// Keeps an already locked axis; otherwise locks once the finger has moved far enough.
    static func lockedAxis(current: Axis?, translation: CGSize) -> Axis? {
        if let current { return current }
        guard hypot(translation.width, translation.height) >= axisLockThreshold else { return nil }
        return axis(for: translation)
    }

    /// What releasing a drag on the revealed bar does.
    enum BarRelease: Equatable {
        /// Select the item at this index (a tap, or the end of a vertical scrub).
        case select(Int)
        /// A horizontal slide: keep the bar revealed (`true`) or hide it (`false`).
        case slide(reveal: Bool)
        case none
    }

    static func barRelease(
        lockedAxis: Axis?,
        releaseIndex: Int?,
        predictedEndTranslation: CGFloat,
        hiddenOffset: CGFloat
    ) -> BarRelease {
        switch lockedAxis {
        case .horizontal:
            return .slide(reveal: shouldReveal(
                isRevealed: true,
                predictedEndTranslation: predictedEndTranslation,
                hiddenOffset: hiddenOffset
            ))
        case .vertical, nil:
            return releaseIndex.map(BarRelease.select) ?? .none
        }
    }

    /// Item height that fits `count` items into `availableHeight`, between `minimum` and `maximum`.
    static func itemHeight(
        availableHeight: CGFloat,
        count: Int,
        spacing: CGFloat,
        padding: CGFloat,
        minimum: CGFloat,
        maximum: CGFloat
    ) -> CGFloat {
        guard count > 0 else { return maximum }
        let content = availableHeight - padding * 2 - spacing * CGFloat(count - 1)
        return min(max(content / CGFloat(count), minimum), maximum)
    }

    /// Index of the item under `locationY` (same coordinate space as `barMinY`), clamped to the items.
    static func scrubIndex(
        locationY: CGFloat,
        barMinY: CGFloat,
        itemHeight: CGFloat,
        spacing: CGFloat,
        padding: CGFloat,
        count: Int
    ) -> Int? {
        guard count > 0, itemHeight > 0 else { return nil }
        let local = locationY - barMinY - padding
        let slot = itemHeight + spacing
        let index = Int((local / slot).rounded(.down))
        return min(max(index, 0), count - 1)
    }
}
