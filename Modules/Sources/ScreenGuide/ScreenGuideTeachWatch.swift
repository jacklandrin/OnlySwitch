import CoreGraphics

/// Notices on this Mac that the user has probably done a step, so that a new picture is worth taking.
/// It never proves that the step was done; the next picture shows that.
public struct ScreenGuideTeachWatch: Sendable {
    enum Event: Equatable, Sendable {
        case nothing
        /// The control moved, or is out of sight.
        case moved(CGRect?)
        /// Something secret is in front.
        case pause(ScreenGuideTeachPause)
        case look
    }

    public static let interval: Duration = .milliseconds(400)
    /// Snapshots without a change before looking, about 0.8 s. Windows need a moment to appear.
    static let quiet = 2
    /// When only a click tells, about 1.6 s, because its effect may still be loading.
    static let quietAfterClick = 4
    /// While the user is typing, about 3 s.
    static let quietWhileTyping = 8

    private let scene: ScreenGuideTeachScene
    private let aim: ScreenGuideTeachAim
    private var highlight: CGRect?
    /// Of the window in the picture, or the first one read since when the app did not answer then.
    private var title: String?
    private var first: ScreenGuideTeachSnapshot.Control?
    private var last: ScreenGuideTeachSnapshot?
    private var quietCount = 0
    private var wasClicked = false
    private var hadMenu = false

    init(_ step: ScreenGuideTeachStep) {
        scene = step.scene
        aim = step.aim
        title = step.scene.title.map(Self.words)
        highlight = step.aim.highlight
    }

    mutating func observe(_ snapshot: ScreenGuideTeachSnapshot) -> Event {
        if let pause = ScreenGuideTeachPolicy.pause(in: snapshot.surroundings), !pause.endsByItself { return .pause(pause) }
        var now = snapshot
        // An app that is too busy to answer has not changed.
        now.title = now.title.map(Self.words)
        title = title ?? now.title
        now.title = now.title ?? last?.title ?? title
        if now.target == .unknown, let last { now.target = last.target }
        // Clicks happen at one moment and would never be quiet.
        now.clicks = []

        if !aim.isText, let highlight, snapshot.clicks.contains(where: highlight.insetBy(dx: -4, dy: -4).contains) { wasClicked = true }
        if now.openMenus > 0 { hadMenu = true }
        if first == nil, case let .found(control) = now.target { first = control }
        quietCount = now == last ? quietCount + 1 : 0
        last = now

        // The picture would not show the menu, and choosing from it is part of the step.
        if now.openMenus == 0, hasChanged(now), quietCount >= needed(now) { return .look }
        let place = place(now)
        if place != highlight {
            highlight = place
            return .moved(place)
        }
        return .nothing
    }

    private func hasChanged(_ now: ScreenGuideTeachSnapshot) -> Bool {
        wasClicked || hadMenu || differs(now)
    }

    private func differs(_ now: ScreenGuideTeachSnapshot) -> Bool {
        if now.surroundings.context?.pid != scene.pid || !isSameWindow(now) || now.windows != scene.windows || now.title != title { return true }
        switch now.target {
        case .gone: return true
        case let .found(control):
            guard let first else { return false }
            return control.contents != first.contents || control.isEnabled != first.isEnabled
        case .unknown: return false
        }
    }

    /// Going to another window of the same app changes neither the list of windows nor the title of this one.
    private func isSameWindow(_ now: ScreenGuideTeachSnapshot) -> Bool {
        scene.windowID == nil || now.surroundings.context?.windowID == scene.windowID
    }

    /// Unread counts, clocks and marks in a title change by themselves, which must not cost a picture each time.
    private static func words(_ title: String) -> String { title.filter(\.isLetter) }

    private func needed(_ now: ScreenGuideTeachSnapshot) -> Int {
        if aim.isText, case let .found(control) = now.target, control.isFocused { return Self.quietWhileTyping }
        return differs(now) ? Self.quiet : Self.quietAfterClick
    }

    private func place(_ now: ScreenGuideTeachSnapshot) -> CGRect? {
        guard now.surroundings.context?.pid == scene.pid else { return nil }
        // The menu bar stays where it is.
        guard let shown = aim.windowFrame else { return aim.highlight }
        guard isSameWindow(now), let frame = now.windowFrame else { return nil }
        switch now.target {
        case let .found(control):
            let visible = control.frame.intersection(frame)
            return visible.isEmpty ? nil : visible
        case .gone: return nil
        case .unknown: return aim.highlight.flatMap { ScreenGuideGeometry.rebased($0, from: shown, to: frame) }
        }
    }
}
