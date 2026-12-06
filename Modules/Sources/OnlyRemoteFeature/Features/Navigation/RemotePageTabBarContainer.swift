import SwiftUI

/// Overlay that owns the gestures of the right-edge page tab bar.
/// Only the edge strip (hidden) or the bar and its dismiss layer (revealed) take touches.
/// The revealed bar has one drag gesture: a tap selects the item under the finger; once the finger moves it
/// locks to an axis: vertical scrubs, switching the page live to the tab under the finger, horizontal slides
/// the bar away. Scrub start/end are reported so the reducer can auto-hide the bar after a scrub.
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
        var locationY: CGFloat?
    }

    @State private var stripDrag: Drag?
    @State private var barDrag: Drag?
    /// Only used to notice a cancelled gesture (no `onEnded`), so the `@State` drags can be cleared.
    @GestureState private var isGestureActive = false
    @State private var barMinY: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let hiddenOffset = RemotePageTabBar.width + Self.trailingMargin + proxy.safeAreaInsets.trailing + 4
            let itemHeight = itemHeight(availableHeight: proxy.size.height - Self.verticalMargin * 2)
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
                    highlighted: previewPage(itemHeight: itemHeight),
                    configuration: configuration,
                    itemHeight: itemHeight,
                    isRevealed: isRevealed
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
                    .gesture(barGesture(hiddenOffset: hiddenOffset, itemHeight: itemHeight))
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

    private func itemHeight(availableHeight: CGFloat) -> CGFloat {
        RemotePageTabBarDrag.itemHeight(
            availableHeight: availableHeight,
            count: configuration.visiblePages.count,
            spacing: RemotePageTabBar.spacing,
            padding: RemotePageTabBar.padding,
            minimum: RemotePageTabBar.minimumItemHeight,
            maximum: RemotePageTabBar.itemSize
        )
    }

    /// The item under the finger while pressing or scrubbing; nil during a horizontal slide.
    private func previewPage(itemHeight: CGFloat) -> RemoteAppPage? {
        guard let barDrag, barDrag.axis != .horizontal, let locationY = barDrag.locationY,
              let index = itemIndex(atY: locationY, itemHeight: itemHeight) else { return nil }
        return configuration.visiblePages[index]
    }

    private func itemIndex(atY locationY: CGFloat, itemHeight: CGFloat) -> Int? {
        RemotePageTabBarDrag.scrubIndex(
            locationY: locationY,
            barMinY: barMinY,
            itemHeight: itemHeight,
            spacing: RemotePageTabBar.spacing,
            padding: RemotePageTabBar.padding,
            count: configuration.visiblePages.count
        )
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

    private func barGesture(hiddenOffset: CGFloat, itemHeight: CGFloat) -> some Gesture {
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
                }
                barDrag = drag
                guard drag.axis == .vertical else { return }
                if previousAxis == nil { onScrubBegan() }
                // Live scrub: the page follows the tab under the finger before release.
                if let index = itemIndex(atY: value.location.y, itemHeight: itemHeight) { select(index: index) }
            }
            .onEnded { value in
                let drag = barDrag ?? Drag(locationY: value.location.y)
                // Commit the item the highlight shows, not the lift point, so a finger roll can't pick a neighbour.
                let release = RemotePageTabBarDrag.barRelease(
                    lockedAxis: drag.axis,
                    releaseIndex: itemIndex(atY: drag.locationY ?? value.location.y, itemHeight: itemHeight),
                    predictedEndTranslation: value.predictedEndTranslation.width,
                    hiddenOffset: hiddenOffset
                )
                if drag.axis == .vertical { onScrubEnded() }
                withAnimation(animation) {
                    barDrag = nil
                    switch release {
                    case let .select(index): select(index: index)
                    case let .slide(reveal): onRevealChanged(reveal)
                    case .none: break
                    }
                }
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
