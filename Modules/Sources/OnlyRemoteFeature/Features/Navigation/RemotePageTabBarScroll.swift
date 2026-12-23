import CoreGraphics

/// Pure geometry of the page tab bar's single column, which scrolls only when the items can't fit even at
/// their smallest height. Offsets are how far the items have moved up: 0 shows the first item, `maximumOffset`
/// the last one.
struct RemotePageTabBarScroll: Equatable {
    /// Auto-scroll speed, in points per second, with the finger at (or past) an edge of the bar.
    static let maximumVelocity: CGFloat = 240
    /// Height of the auto-scroll zone at each end of the bar; never more than a third of the bar.
    private static let edgeZoneHeight: CGFloat = 40
    /// A shortfall up to this is layout rounding, not overflow.
    private static let fitTolerance: CGFloat = 0.5

    /// Number of items in the column.
    let count: Int
    /// Vertical space between items.
    let spacing: CGFloat
    /// Space before the first and after the last item.
    let padding: CGFloat
    /// Height of each item: shrunk to fit while possible, otherwise the maximum so the targets stay large.
    let itemHeight: CGFloat
    /// Height of all items with spacing and padding.
    let contentHeight: CGFloat
    /// Visible height of the bar.
    let viewportHeight: CGFloat
    /// Whether the items overflow the bar.
    let isScrollable: Bool

    init(
        availableHeight: CGFloat,
        count: Int,
        spacing: CGFloat,
        padding: CGFloat,
        minimumItemHeight: CGFloat,
        maximumItemHeight: CGFloat
    ) {
        let count = max(count, 0)
        let gaps = spacing * CGFloat(max(count - 1, 0))
        let smallestContent = minimumItemHeight * CGFloat(count) + gaps + padding * 2
        let isScrollable = count > 0 && availableHeight < smallestContent - Self.fitTolerance
        let itemHeight = isScrollable ? maximumItemHeight : RemotePageTabBarDrag.itemHeight(
            availableHeight: availableHeight,
            count: count,
            spacing: spacing,
            padding: padding,
            minimum: minimumItemHeight,
            maximum: maximumItemHeight
        )
        let contentHeight = itemHeight * CGFloat(count) + gaps + padding * 2

        self.count = count
        self.spacing = spacing
        self.padding = padding
        self.itemHeight = itemHeight
        self.contentHeight = contentHeight
        self.viewportHeight = isScrollable ? max(availableHeight, 0) : contentHeight
        self.isScrollable = isScrollable
    }

    /// The farthest the items can scroll; 0 when they fit.
    var maximumOffset: CGFloat { max(contentHeight - viewportHeight, 0) }

    /// `offset` limited to the scroll range, so a value kept across a rotation stays valid.
    func clampedOffset(_ offset: CGFloat) -> CGFloat {
        min(max(offset, 0), maximumOffset)
    }

    /// The offset closest to `current` that shows the item at `index` with part of its neighbours peeking.
    /// The first and last items scroll fully to their end. Invalid indices only clamp `current`.
    func offset(revealing index: Int, from current: CGFloat) -> CGFloat {
        let current = clampedOffset(current)
        guard (0..<count).contains(index) else { return current }
        if index == 0 { return 0 }
        if index == count - 1 { return maximumOffset }

        let slot = itemHeight + spacing
        let top = padding + CGFloat(index) * slot
        let peek = max(min(slot / 2, (viewportHeight - itemHeight) / 2), 0)
        let lowest = top + itemHeight + peek - viewportHeight
        let highest = top - peek
        // A viewport shorter than one item can't satisfy both ends, so centre the item.
        guard lowest <= highest else { return clampedOffset((lowest + highest) / 2) }
        return clampedOffset(min(max(current, lowest), highest))
    }

    /// Index of the item under `locationY` (same coordinate space as `barMinY`, the top of the visible bar).
    /// A finger beyond the bar picks the item at that edge, not one scrolled out of sight.
    func itemIndex(locationY: CGFloat, barMinY: CGFloat, offset: CGFloat) -> Int? {
        let visibleY = min(max(locationY - barMinY, 0), viewportHeight)
        return RemotePageTabBarDrag.scrubIndex(
            locationY: visibleY + clampedOffset(offset),
            barMinY: 0,
            itemHeight: itemHeight,
            spacing: spacing,
            padding: padding,
            count: count
        )
    }

    /// Whether `locationY` is in the auto-scroll zone at either end of the bar, or beyond it.
    func isInEdgeZone(locationY: CGFloat, barMinY: CGFloat) -> Bool {
        let local = locationY - barMinY
        return local < zoneHeight || local > viewportHeight - zoneHeight
    }

    /// Scroll speed in points per second for a scrubbing finger: negative towards the first item, positive
    /// towards the last, ramping up to `maximumVelocity` at the edge. 0 outside the zones, when the items fit
    /// and at the end being scrolled to.
    ///
    /// A scrub that started inside a zone (`hasLeftEdgeZone` false) only scrolls in the direction the finger
    /// has moved (`translationY`), so grabbing an item near one end doesn't run the list away from it.
    func autoScrollVelocity(
        locationY: CGFloat,
        barMinY: CGFloat,
        offset: CGFloat,
        translationY: CGFloat,
        hasLeftEdgeZone: Bool
    ) -> CGFloat {
        let zone = zoneHeight
        guard isScrollable, zone > 0 else { return 0 }
        let local = locationY - barMinY
        let offset = clampedOffset(offset)

        if local < zone {
            guard offset > 0, hasLeftEdgeZone || translationY < 0 else { return 0 }
            return -Self.maximumVelocity * min((zone - local) / zone, 1)
        }
        let depth = local - (viewportHeight - zone)
        guard depth > 0, offset < maximumOffset, hasLeftEdgeZone || translationY > 0 else { return 0 }
        return Self.maximumVelocity * min(depth / zone, 1)
    }

    private var zoneHeight: CGFloat { max(min(Self.edgeZoneHeight, viewportHeight / 3), 0) }
}
