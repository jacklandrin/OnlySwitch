import SwiftUI
import UIKit

/// The UIKit touch surface. It only forwards raw touches to the pure classifier and emits its gestures.
struct RemoteTrackpadSurface: UIViewRepresentable {
    /// True while the Trackpad tab is selected; the enclosing paging scroll view must not steal swipes.
    let isPagingLocked: Bool
    let onGestures: @MainActor ([RemoteTrackpadGesture]) -> Void

    func makeUIView(context: Context) -> RemoteTrackpadTouchView {
        let view = RemoteTrackpadTouchView()
        view.onGestures = onGestures
        view.isPagingLocked = isPagingLocked
        return view
    }

    func updateUIView(_ view: RemoteTrackpadTouchView, context: Context) {
        view.onGestures = onGestures
        view.isPagingLocked = isPagingLocked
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

    private var classifier = RemoteTrackpadGestureClassifier()
    private let origin = ContinuousClock.now
    private let haptics = UIImpactFeedbackGenerator(style: .light)
    private weak var lockedScrollView: UIScrollView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isExclusiveTouch = true
        backgroundColor = .clear
    }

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

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        process(event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        process(event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        process(event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        emit(classifier.cancel())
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
    private func updatePagingLock() {
        guard isPagingLocked, window != nil else {
            restorePaging()
            return
        }
        guard lockedScrollView == nil else { return }
        var ancestor = superview
        while let current = ancestor {
            if let scrollView = current as? UIScrollView {
                scrollView.panGestureRecognizer.isEnabled = false
                lockedScrollView = scrollView
                return
            }
            ancestor = current.superview
        }
    }

    private func restorePaging() {
        lockedScrollView?.panGestureRecognizer.isEnabled = true
        lockedScrollView = nil
    }
}
