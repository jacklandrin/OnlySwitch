import AppKit

@MainActor
final class AppKitSystemMonitorStatusItemFactory: SystemMonitorStatusItemFactory {
    func makeStatusItem() -> any SystemMonitorStatusItemHandle {
        AppKitSystemMonitorStatusItem(
            item: NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        )
    }
}

@MainActor
final class AppKitSystemMonitorStatusItem: SystemMonitorStatusItemHandle {
    private let item: NSStatusItem
    private let actionTarget = ActionTarget()
    private var presentation: SystemMonitorStatusItemPresentation?
    private var isRemoved = false

    init(item: NSStatusItem) {
        self.item = item
        StatusBarController.configureStatusItem(item)

        guard let button = item.button else { return }
        button.title = ""
        button.imagePosition = .imageOnly
        // On the press, like the main item: a release comes after an outside-click monitor closed the list.
        button.sendAction(on: [.leftMouseDown])
        button.target = actionTarget
        button.action = #selector(ActionTarget.performAction)
    }

    func update(_ presentation: SystemMonitorStatusItemPresentation) {
        guard presentation != self.presentation, let button = item.button else { return }
        if presentation.width != self.presentation?.width {
            item.length = presentation.width
        }
        self.presentation = presentation
        // Let AppKit host the indicator image without laying out custom button subviews.
        button.image = SystemMonitorStatusItemImage.make(
            for: presentation,
            height: NSStatusBar.system.thickness
        )
        button.toolTip = presentation.toolTip
        button.setAccessibilityLabel(presentation.accessibilityLabel)
    }

    func restoreVisibility() {
        item.isVisible = true
    }

    func setAction(_ action: @escaping @MainActor () -> Void) {
        actionTarget.action = action
    }

    var screenFrame: CGRect? {
        guard let button = item.button, let window = button.window else { return nil }
        // The edges of the screen belong to the item too.
        return window.convertToScreen(button.convert(button.bounds, to: nil)).insetBy(dx: 0, dy: -3)
    }

    func remove() {
        guard !isRemoved else { return }
        isRemoved = true
        actionTarget.action = nil
        NSStatusBar.system.removeStatusItem(item)
    }

    @MainActor
    private final class ActionTarget: NSObject {
        var action: (@MainActor () -> Void)?

        @objc func performAction() {
            action?()
        }
    }
}
