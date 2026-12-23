import SwiftUI

/// Overlay that owns the gestures of the right-edge page tab bar.
/// Only the edge strip (hidden) or the bar and its dismiss layer (revealed) take touches.
/// The revealed bar has one drag gesture: a tap selects the item under the finger; once the finger moves it
/// locks to an axis: vertical scrubs, switching the page live to the tab under the finger, horizontal slides
/// the bar away. Scrub start/end are reported so the reducer can auto-hide the bar after a scrub.
/// When the tabs overflow the screen the bar scrolls: a scrubbing finger held at its top or bottom edge
/// auto-scrolls, and otherwise the selected tab is kept in view.
struct RemotePageTabBarContainer: View {
    private static let trailingMargin: CGFloat = 8
    private static let verticalMargin: CGFloat = 8
    private static let edgeStripWidth: CGFloat = 20

    let isRevealed: Bool
    let selection: RemoteAppPage
    let configuration: RemoteTabConfiguration
    let onRevealChanged: (Bool) -> Void
    let onSelect: (RemoteAppPage) -> Void
    var onScrubBegan: () -> Void = {}
    var onScrubEnded: () -> Void = {}
    /// iPad pointer reached the right edge while the bar is hidden.
    var onEdgeHovered: () -> Void = {}
    /// iPad pointer entering/leaving the revealed bar (including its margin to the edge).
    var onPointerHoverChanged: (Bool) -> Void = { _ in }

    /// Progress of the drag in flight. Kept in `@State`, not `@GestureState`: a gesture state resets on
    /// lift, unanimated and before `onEnded`, which made the bar snap back to its start before animating
    /// to the result, and flashed the highlight back to the old tab. `onEnded` clears it together with
    /// the result in one animated transaction instead.
    private struct Drag: Equatable {
        var axis: Axis?
        var translationX: CGFloat = 0
        var translationY: CGFloat = 0
        var locationY: CGFloat?
        /// Whether the finger has been outside both auto-scroll zones since touch-down.
        var hasLeftEdgeZone = false
    }

    @State private var stripDrag: Drag?
    @State private var barDrag: Drag?
    /// Only used to notice a cancelled gesture (no `onEnded`), so the `@State` drags can be cleared.
    @GestureState private var isGestureActive = false
    @State private var barMinY: CGFloat = 0
    /// May be out of range after a rotation; read it through `clampedOffset`.
    @State private var scrollOffset: CGFloat = 0
    /// The latest geometry, for the auto-scroll loop and other closures that outlive one `body`.
    @State private var scrollGeometry: RemotePageTabBarScroll?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let hiddenOffset = RemotePageTabBar.width + Self.trailingMargin + proxy.safeAreaInsets.trailing + 4
            let scroll = scrollLayout(availableHeight: proxy.size.height - Self.verticalMargin * 2)
            let isAutoScrolling = isRevealed && isGestureActive && autoScrollVelocity(in: scroll) != 0
            let offset = RemotePageTabBarDrag.offset(
                isRevealed: isRevealed,
                translation: (isRevealed ? barDrag : stripDrag)?.translationX ?? 0,
                hiddenOffset: hiddenOffset
            )
            ZStack(alignment: .trailing) {
                if isRevealed {
                    Button { commit(false) } label: {
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hide Page Tabs")
                    .ignoresSafeArea()
                }

                RemotePageTabBar(
                    selection: selection,
                    highlighted: previewPage(in: scroll),
                    configuration: configuration,
                    scroll: scroll,
                    scrollOffset: scroll.clampedOffset(scrollOffset),
                    isRevealed: isRevealed,
                    onFocus: { revealPage($0, in: scroll, animated: true) }
                ) { onSelect($0) }
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { barMinY = $0 }
                    .padding(.trailing, Self.trailingMargin)
                    .padding(.vertical, Self.verticalMargin)
                    // Hover region spans the bar and its margin to the edge, so a pointer parked at the
                    // screen edge beside the bar still counts as "on the bar" (it also accepts the bar drag).
                    .contentShape(Rectangle())
                    .onHover { isHovering in
                        if isRevealed || isHovering == false { onPointerHoverChanged(isHovering) }
                    }
                    .offset(x: offset)
                    .gesture(barGesture(hiddenOffset: hiddenOffset, scroll: scroll))
                    .accessibilityHidden(isRevealed == false && stripDrag == nil)
                    .accessibilityAction(.escape) { commit(false) }

                if isRevealed == false {
                    RemotePageTabBarEdgeStrip(
                        width: Self.edgeStripWidth,
                        gesture: stripGesture(hiddenOffset: hiddenOffset),
                        onShow: { commit(true) },
                        onPointerEntered: { withAnimation(animation) { onEdgeHovered() } }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .modifier(RemotePageTabBarAutoScrollTicker(isActive: isAutoScrolling) { autoScroll(seconds: $0) })
            // First layout and rotation.
            .onChange(of: scroll, initial: true) { _, scroll in
                scrollGeometry = scroll
                // A finger position from before a rotation must not keep scrolling the new layout.
                barDrag?.locationY = nil
                barDrag?.hasLeftEdgeZone = false
                revealPage(selection, in: scroll, animated: false)
            }
            .onChange(of: configuration.visiblePages) { revealPage(selection, in: scroll, animated: false) }
            .onChange(of: selection) { revealPage(selection, in: scroll, animated: isRevealed) }
            .onChange(of: isRevealed) {
                if isRevealed { revealPage(selection, in: scroll, animated: false) }
            }
            // A cancelled drag, or a selection that changed during one.
            .onChange(of: barDrag == nil) { _, isIdle in
                if isIdle, isRevealed { revealPage(selection, in: scroll, animated: true) }
            }
            // The hidden bar is about to be dragged into view.
            .onChange(of: stripDrag != nil) { _, isDragging in
                if isDragging { revealPage(selection, in: scroll, animated: false) }
            }
            // Live scrub while the list moves under a stationary finger.
            .onChange(of: scrollOffset) {
                guard barDrag?.axis == .vertical, let locationY = barDrag?.locationY,
                      let index = itemIndex(atY: locationY, in: scroll) else { return }
                select(index: index)
            }
        }
        .onChange(of: isGestureActive) { _, isActive in
            guard isActive == false else { return }
            // A gesture state can reset before `onEnded` runs, so wait briefly: after a normal lift
            // `onEnded` has cleared the drags by then. If the gesture was cancelled (no `onEnded`),
            // settle back to the current state.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                guard isGestureActive == false, stripDrag != nil || barDrag != nil else { return }
                if barDrag?.axis == .vertical { onScrubEnded() }
                withAnimation(animation) {
                    stripDrag = nil
                    barDrag = nil
                }
            }
        }
    }

    private func scrollLayout(availableHeight: CGFloat) -> RemotePageTabBarScroll {
        RemotePageTabBarScroll(
            availableHeight: availableHeight,
            count: configuration.visiblePages.count,
            spacing: RemotePageTabBar.spacing,
            padding: RemotePageTabBar.padding,
            minimumItemHeight: RemotePageTabBar.minimumItemHeight,
            maximumItemHeight: RemotePageTabBar.itemSize
        )
    }

    /// The item under the finger while pressing or scrubbing; nil during a horizontal slide.
    private func previewPage(in scroll: RemotePageTabBarScroll) -> RemoteAppPage? {
        guard let barDrag, barDrag.axis != .horizontal, let locationY = barDrag.locationY,
              let index = itemIndex(atY: locationY, in: scroll) else { return nil }
        return configuration.visiblePages[index]
    }

    private func itemIndex(atY locationY: CGFloat, in scroll: RemotePageTabBarScroll) -> Int? {
        scroll.itemIndex(locationY: locationY, barMinY: barMinY, offset: scrollOffset)
    }

    /// Non-zero only for a vertical scrub held in an edge zone, so a tap never scrolls.
    private func autoScrollVelocity(in scroll: RemotePageTabBarScroll) -> CGFloat {
        guard let barDrag, barDrag.axis == .vertical, let locationY = barDrag.locationY else { return 0 }
        return scroll.autoScrollVelocity(
            locationY: locationY,
            barMinY: barMinY,
            offset: scrollOffset,
            translationY: barDrag.translationY,
            hasLeftEdgeZone: barDrag.hasLeftEdgeZone
        )
    }

    /// One auto-scroll frame. Reads only `@State`: the loop outlives the `body` that started it.
    private func autoScroll(seconds: CGFloat) {
        guard let scrollGeometry else { return }
        let velocity = autoScrollVelocity(in: scrollGeometry)
        guard velocity != 0 else { return }
        scrollOffset = scrollGeometry.clampedOffset(
            scrollGeometry.clampedOffset(scrollOffset) + velocity * seconds
        )
    }

    private func revealOffset(of page: RemoteAppPage, in scroll: RemotePageTabBarScroll) -> CGFloat {
        guard let index = configuration.visiblePages.firstIndex(of: page) else {
            return scroll.clampedOffset(scrollOffset)
        }
        return scroll.offset(revealing: index, from: scrollOffset)
    }

    /// Brings `page` into view, unless a bar drag is in charge of the scroll position.
    private func revealPage(_ page: RemoteAppPage, in scroll: RemotePageTabBarScroll, animated: Bool) {
        guard barDrag == nil else { return }
        withAnimation(animated ? animation : nil) {
            scrollOffset = revealOffset(of: page, in: scroll)
        }
    }

    private func select(index: Int) {
        let pages = configuration.visiblePages
        guard pages.indices.contains(index), pages[index] != selection else { return }
        onSelect(pages[index])
    }

    // Global space: the bar moves with the finger, so local coordinates would feed back into the drag.
    private func stripGesture(hiddenOffset: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($isGestureActive) { _, state, _ in state = true }
            .onChanged { value in
                stripDrag = Drag(axis: .horizontal, translationX: value.translation.width)
            }
            .onEnded { value in
                let reveal = RemotePageTabBarDrag.shouldReveal(
                    isRevealed: false,
                    predictedEndTranslation: value.predictedEndTranslation.width,
                    hiddenOffset: hiddenOffset
                )
                withAnimation(animation) {
                    stripDrag = nil
                    onRevealChanged(reveal)
                }
            }
    }

    private func barGesture(hiddenOffset: CGFloat, scroll: RemotePageTabBarScroll) -> some Gesture {
        // Distance 0 so a plain tap is handled here too (items are not buttons).
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isGestureActive) { _, state, _ in state = true }
            .onChanged { value in
                var drag = barDrag ?? Drag()
                let previousAxis = drag.axis
                drag.axis = RemotePageTabBarDrag.lockedAxis(current: drag.axis, translation: value.translation)
                if drag.axis == .horizontal {
                    drag.translationX = value.translation.width
                } else {
                    drag.locationY = value.location.y
                    drag.translationY = value.translation.height
                    if scroll.isInEdgeZone(locationY: value.location.y, barMinY: barMinY) == false {
                        drag.hasLeftEdgeZone = true
                    }
                }
                barDrag = drag
                guard drag.axis == .vertical else { return }
                if previousAxis == nil { onScrubBegan() }
                // Live scrub: the page follows the tab under the finger before release.
                if let index = itemIndex(atY: value.location.y, in: scroll) { select(index: index) }
            }
            .onEnded { value in
                let drag = barDrag ?? Drag(locationY: value.location.y)
                // Commit the item the highlight shows, not the lift point, so a finger roll can't pick a neighbour.
                let release = RemotePageTabBarDrag.barRelease(
                    lockedAxis: drag.axis,
                    releaseIndex: itemIndex(atY: drag.locationY ?? value.location.y, in: scroll),
                    predictedEndTranslation: value.predictedEndTranslation.width,
                    hiddenOffset: hiddenOffset
                )
                withAnimation(animation) {
                    barDrag = nil
                    switch release {
                    case let .select(index):
                        select(index: index)
                        scrollOffset = scroll.offset(revealing: index, from: scrollOffset)
                    case let .slide(reveal):
                        onRevealChanged(reveal)
                        if reveal { scrollOffset = revealOffset(of: selection, in: scroll) }
                    case .none: break
                    }
                }
                // Last: a selection sent after it would cancel the auto-hide it schedules.
                if drag.axis == .vertical { onScrubEnded() }
            }
    }

    private var animation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .snappy
    }

    private func commit(_ revealed: Bool) {
        withAnimation(animation) {
            onRevealChanged(revealed)
        }
    }
}
