import Foundation

/// One click on a second row icon: a rebuilt menu, a direct press, or a temporary reveal followed by a collapse.
/// The token is checked after every suspension, so a replaced click has no further effects.
@MainActor
struct MenuBarActivationRunner {
    enum Ending: Equatable { case kept, leftExpanded }

    let coordinator: MenuBarIconHidingCoordinator
    let session: MenuBarInteractionSession
    let client: MenuBarRowAX
    var display: () -> UInt32?
    var willReveal: () -> Void
    var leaveExpanded: () async -> Void
    /// Whether the popup of the replaced click is still on screen.
    var previousPopupOpen: () -> Bool = { false }
    /// Returns the chosen entry.
    var presentMenu: (MenuBarMenuSnapshot, MenuBarPopupPlacement.Anchor) async -> Int? = { _, _ in nil }

    /// Returns nil when the click was replaced.
    func run(
        _ item: MenuBarRowItem, secondary: Bool, token: UUID, context: MenuBarActivationContext
    ) async -> Ending? {
        guard session.acceptsActivation(token) else { return nil }
        // System items only offer a press, so a secondary click behaves like a primary one.
        let secondary = secondary && !item.isSystem
        let perform = secondary ? client.showMenu : client.activate
        let tracker = context.tracker
        guard display() == item.display else {
            return coordinator.appliedCollapse == true ? .kept : await leave(token)
        }

        // A system menu would cover the row, so an ordinary one is rebuilt below the icon.
        if !secondary, !item.isSystem, let anchor = context.anchor {
            let snapshot = await client.menu(item)
            guard session.acceptsActivation(token) else { return nil }
            if let snapshot {
                // The token stays valid when the row is closed over a revealed bar.
                if !tracker.isAbandoned, display() == item.display {
                    let choice = await presentMenu(snapshot, anchor)
                    guard session.acceptsActivation(token) else { return nil }
                    if let choice, !tracker.isAbandoned {
                        // A failed pick only ends the click; the status item is never pressed instead.
                        _ = await client.pick(item, snapshot, choice)
                        guard session.acceptsActivation(token) else { return nil }
                    }
                }
                // An earlier click may have revealed the bar, or still be doing so.
                return await collapse(token)
            }
            guard display() == item.display else {
                return coordinator.appliedCollapse == true ? .kept : await leave(token)
            }
        }

        // Hidden system items are absent from the AX tree until revealed.
        if !item.isSystem, coordinator.backend == .nativeVisibilityAssertion,
           coordinator.appliedCollapse == true {
            let result = await perform(item, context)
            guard session.acceptsActivation(token) else { return nil }
            if tracker.refusedPress || secondary || !result.requiresReveal { return .kept }
            guard display() == item.display else { return .kept }
        }

        // Always queued: an earlier click may still be collapsing.
        willReveal()
        do {
            try await coordinator.temporary(false) { session.acceptsActivation(token) && !Task.isCancelled }
        } catch {
            return await leave(token)
        }
        guard session.acceptsActivation(token) else { return nil }
        guard display() == item.display else { return await leave(token) }

        let presses = tracker.pressCount
        let result = await perform(item, context)
        guard session.acceptsActivation(token) else { return nil }
        // The row was closed before the press could happen, so there is nothing to wait for.
        let skipped = tracker.refusedPress || (tracker.isAbandoned && tracker.pressCount == presses)
        // An unavailable system item was removed while hidden; collapsing again refreshes the list.
        guard skipped || result == .finished || ((secondary || item.isSystem) && result == .unavailable) else {
            return await leave(token)
        }
        return await collapse(token)
    }

    private func collapse(_ token: UUID) async -> Ending? {
        // Never collapse over a menu whose close could not be verified.
        guard !previousPopupOpen() else { return await leave(token) }
        do {
            try await coordinator.temporary(true) { session.acceptsActivation(token) && !Task.isCancelled }
        } catch {
            return await leave(token)
        }
        return session.acceptsActivation(token) ? .kept : nil
    }

    private func leave(_ token: UUID) async -> Ending? {
        guard session.acceptsActivation(token) else { return nil }
        // Never time out and hide a menu whose close could not be verified.
        await leaveExpanded()
        return .leftExpanded
    }
}
