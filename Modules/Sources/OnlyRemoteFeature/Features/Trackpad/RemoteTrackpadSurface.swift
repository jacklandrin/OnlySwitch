import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import os

private let logger = Logger(subsystem: "jacklandrin.OnlySwitchRemote", category: "Trackpad")

/// The UIKit touch surface. It only forwards raw touches to the pure classifier and emits its gestures.
struct RemoteTrackpadSurface: UIViewRepresentable {
    /// True while the Trackpad tab is selected; the enclosing paging scroll view must not steal swipes.
    let isPagingLocked: Bool
    let gestureOptions: RemoteTrackpadGestureOptions
    let onGestures: @MainActor ([RemoteTrackpadGesture]) -> Void

    func makeUIView(context: Context) -> RemoteTrackpadTouchView {
        let view = RemoteTrackpadTouchView()
        view.onGestures = onGestures
        view.isPagingLocked = isPagingLocked
        view.gestureOptions = gestureOptions
        return view
    }

    func updateUIView(_ view: RemoteTrackpadTouchView, context: Context) {
        view.onGestures = onGestures
        view.isPagingLocked = isPagingLocked
        view.gestureOptions = gestureOptions
    }

    static func dismantleUIView(_ view: RemoteTrackpadTouchView, coordinator: ()) {
        view.isPagingLocked = false
    }
}

@MainActor
final class RemoteTrackpadTouchView: UIView {
    var onGestures: (@MainActor ([RemoteTrackpadGesture]) -> Void)?
    var isPagingLocked = false {
        didSet { updatePagingLock() }
    }

    var gestureOptions: RemoteTrackpadGestureOptions {
        get { classifier.configuration.gestures }
        set { classifier.configuration.gestures = newValue }
    }

    private var classifier = RemoteTrackpadGestureClassifier()
    private let origin = ContinuousClock.now
    private let haptics = UIImpactFeedbackGenerator(style: .light)
    private weak var lockedScrollView: UIScrollView?
    private let pagingBlocker = RemoteTrackpadPagingBlocker()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isExclusiveTouch = true
        backgroundColor = .clear
        pagingBlocker.isEnabled = false
        addGestureRecognizer(pagingBlocker)
    }

    /// Turns off iPadOS text-editing gestures (three-finger undo/redo swipes, copy/paste pinches, edit menu taps).
    /// UIKit reads this from the first responder, so the surface becomes first responder while it is locked.
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    override var canBecomeFirstResponder: Bool { true }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            emit(classifier.cancel())
            restorePaging()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updatePagingLock()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Rotation and size-class changes can rebuild the paging container; re-apply the lock every layout pass.
        updatePagingLock()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        updatePagingLock()
        process(event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        process(event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        process(event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        let lastTouches = touches.map {
            RemoteTrackpadTouch(id: ObjectIdentifier($0).hashValue, location: $0.location(in: self))
        }
        let travel = classifier.travel(to: lastTouches)
        let gestures = classifier.cancel(lastTouches: lastTouches)
        logger.debug(
            """
            Trackpad touches cancelled by the system (\(touches.count, privacy: .public) touches, \
            travel: \(Int(travel.dx), privacy: .public),\(Int(travel.dy), privacy: .public), \
            rescued: \(String(describing: gestures), privacy: .public))
            """
        )
        emit(gestures)
    }

    private func process(_ event: UIEvent?) {
        // Only this view's touches: `allTouches` also includes fingers resting on other views (e.g. the tab bar).
        let active = (event?.touches(for: self) ?? []).filter { $0.phase != .ended && $0.phase != .cancelled }
        let samples = active.map {
            RemoteTrackpadTouch(id: ObjectIdentifier($0).hashValue, location: $0.location(in: self))
        }
        emit(classifier.touchesChanged(samples, at: ContinuousClock.now - origin))
    }

    private func emit(_ gestures: [RemoteTrackpadGesture]) {
        guard gestures.isEmpty == false else { return }
        for gesture in gestures {
            switch gesture {
            case .tap, .dragBegan: haptics.impactOccurred()
            case .pointer, .dragEnded, .scroll, .pinch, .swipe: break
            }
        }
        onGestures?(gestures)
    }

    // MARK: Paging guard

    /// Belt and braces next to `.scrollDisabled`: stop the enclosing paging scroll view from recognizing swipes.
    /// The ancestor is looked up again on every call because the page container may swap its scroll view
    /// (for example after rotation), and SwiftUI may re-enable its pan gesture on layout.
    private func updatePagingLock() {
        pagingBlocker.isEnabled = isPagingLocked && window != nil
        guard isPagingLocked, window != nil else {
            restorePaging()
            if isFirstResponder { resignFirstResponder() }
            return
        }
        if isFirstResponder == false { becomeFirstResponder() }
        let scrollView = nearestScrollView()
        if lockedScrollView !== scrollView {
            restorePaging()
            lockedScrollView = scrollView
        }
        if scrollView?.panGestureRecognizer.isEnabled == true {
            scrollView?.panGestureRecognizer.isEnabled = false
        }
    }

    private func nearestScrollView() -> UIScrollView? {
        var ancestor = superview
        while let current = ancestor {
            if let scrollView = current as? UIScrollView { return scrollView }
            ancestor = current.superview
        }
        return nil
    }

    private func restorePaging() {
        lockedScrollView?.panGestureRecognizer.isEnabled = true
        lockedScrollView = nil
    }
}

/// Never recognizes; while any finger is on the trackpad it stays possible, and every ancestor scroll view's
/// pan gesture is made to wait for it to fail. That keeps the page container from paging even if its pan
/// gesture gets re-enabled behind our back.
@MainActor
final class RemoteTrackpadPagingBlocker: UIGestureRecognizer {
    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func shouldBeRequiredToFail(by otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let scrollView = otherGestureRecognizer.view as? UIScrollView, let view else { return false }
        return view.isDescendant(of: scrollView)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        failWhenNoFingersRemain(event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        failWhenNoFingersRemain(event)
    }

    private func failWhenNoFingersRemain(_ event: UIEvent) {
        let remaining = (event.allTouches ?? []).filter {
            $0.gestureRecognizers?.contains(self) == true && $0.phase != .ended && $0.phase != .cancelled
        }
        if remaining.isEmpty { state = .failed }
    }
}
