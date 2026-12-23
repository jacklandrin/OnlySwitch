import KeyboardShortcuts

extension AppDelegate {
    /// The pet's menu action, or nil where no model can be used.
    var askAboutScreenAction: (@MainActor () -> Void)? {
        guard #available(macOS 26.0, *) else { return nil }
        return { [weak self] in self?.screenGuideCoordinator?.toggle() }
    }

    func setupScreenGuide() {
        guard #available(macOS 26.0, *) else { return }
        screenGuideCoordinator = ScreenGuideCoordinator { [weak self] in self?.desktopPetController }
        KeyboardShortcuts.onKeyDown(for: .askAboutScreen) { [weak self] in
            // Handlers run in no fixed order. With one shortcut for both, a short talk press already opens the text field.
            guard KeyboardShortcuts.getShortcut(for: .askAboutScreen) != KeyboardShortcuts.getShortcut(for: .talkAboutScreen)
            else { return }
            self?.screenGuideCoordinator?.toggle()
        }
        KeyboardShortcuts.onKeyDown(for: .talkAboutScreen) { [weak self] in
            self?.screenGuideCoordinator?.talkKeyDown()
        }
        KeyboardShortcuts.onKeyUp(for: .talkAboutScreen) { [weak self] in
            self?.screenGuideCoordinator?.talkKeyUp()
        }
    }
}
