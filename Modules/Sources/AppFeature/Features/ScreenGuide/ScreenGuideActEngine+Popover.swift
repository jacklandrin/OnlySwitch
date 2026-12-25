import ApplicationServices
import Extensions
import os
import ScreenGuide

/// Drawing tools are often chosen in a popover that stays open over the canvas. It is a window of its own, so the picture the
/// model draws in does not show it, and strokes there would be refused.
extension ScreenGuideActEngine {
    private static var searchBudget: Duration { .milliseconds(500) }
    private static var closingChecks: Int { 10 }
    private static var closingInterval: Duration { .milliseconds(50) }

    /// Dismisses an open popover the way Escape does, before a drawing is judged. Only one without any text field and
    /// without a button that applies or cancels, because what was typed or chosen could be lost with it. It loses nothing, so it
    /// needs no confirmation and may also happen while the user speaks.
    func closePopover(run: UUID, in root: Walker.Root, pid: pid_t) async {
        guard let popover = Walker(backend: backend, pid: pid).dismissablePopover(in: root, until: .now + Self.searchBudget), !isOver(run),
              backend.actions(of: popover)?.contains(kAXCancelAction) == true else { return }
        let error = backend.perform(kAXCancelAction, on: popover)
        var isClosed = false
        for _ in 0..<Self.closingChecks where !isClosed && !isOver(run) {
            try? await clock.sleep(for: Self.closingInterval)
            if case .gone = backend.read([kAXRoleAttribute], of: popover) { isClosed = true }
        }
        Logger.screenGuide.notice("Act popover before drawing: AX \(error.rawValue, privacy: .public), closed \(isClosed, privacy: .public)")
    }
}
