import AppKit

/// Shows a rebuilt menu below the second row and returns the chosen entry.
@MainActor
final class MenuBarMenuPresenter: NSObject {
    private final class Presentation {
        let menu: NSMenu
        let continuation: CheckedContinuation<Int?, Never>
        var choice: Int?
        var cancelled = false

        init(menu: NSMenu, continuation: CheckedContinuation<Int?, Never>) {
            self.menu = menu
            self.continuation = continuation
        }
    }

    private let schedule: @MainActor (@escaping @MainActor () -> Void) -> Void
    private let popUp: @MainActor (NSMenu, CGPoint) -> Bool
    private let now: () -> ContinuousClock.Instant
    private var current: Presentation?
    /// When tracking last returned.
    private(set) var closedAt: ContinuousClock.Instant?

    init(
        // Tracking runs a nested loop. Started from a main queue job it would stall that queue
        // until the menu closed, so it starts from the run loop, in the default mode only.
        schedule: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { block in
            RunLoop.main.perform { MainActor.assumeIsolated { block() } }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        },
        popUp: @escaping @MainActor (NSMenu, CGPoint) -> Bool = { menu, location in
            menu.popUp(positioning: nil, at: location, in: nil)
        },
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        self.schedule = schedule
        self.popUp = popUp
        self.now = now
    }

    func present(_ snapshot: MenuBarMenuSnapshot, anchor: MenuBarPopupPlacement.Anchor) async -> Int? {
        cancel()
        let menu = Self.menu(snapshot.entries, target: self, action: #selector(choose(_:)))
        let location = MenuBarPopupPlacement.menuLocation(size: menu.size, anchor: anchor)
        return await withCheckedContinuation { continuation in
            let presentation = Presentation(menu: menu, continuation: continuation)
            current = presentation
            // Only the scheduled blocks resume, so it happens exactly once.
            schedule { self.track(presentation, at: location) }
        }
    }

    /// Before tracking the menu never opens; during tracking the choice is dropped.
    func cancel() {
        current?.cancelled = true
        current?.menu.cancelTrackingWithoutAnimation()
    }

    static func menu(_ entries: [MenuBarMenuEntry], target: AnyObject?, action: Selector?) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in entries {
            guard entry.kind != .separator else {
                menu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
            item.tag = entry.id
            item.isEnabled = entry.enabled
            item.state = switch entry.mark {
            case .none: .off
            case .on: .on
            case .mixed: .mixed
            }
            if let key = entry.key {
                item.keyEquivalent = key.character
                item.keyEquivalentModifierMask = key.modifiers
            }
            if entry.kind == .item {
                item.action = action
                item.target = target
            }
            if entry.kind == .submenu {
                item.submenu = Self.menu(entry.children, target: target, action: action)
            }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func choose(_ sender: NSMenuItem) {
        var root = sender.menu
        while let parent = root?.supermenu { root = parent }
        guard let current, root === current.menu else { return }
        current.choice = sender.tag
    }

    private func track(_ presentation: Presentation, at location: CGPoint) {
        guard !presentation.cancelled else { return finish(presentation) }
        let selected = popUp(presentation.menu, location)
        closedAt = now()
        if selected, presentation.choice == nil, !presentation.cancelled {
            // The action may arrive only after tracking has returned.
            schedule { self.finish(presentation) }
        } else {
            finish(presentation)
        }
    }

    private func finish(_ presentation: Presentation) {
        if current === presentation { current = nil }
        presentation.continuation.resume(returning: presentation.cancelled ? nil : presentation.choice)
    }
}
