import AppKit
import Testing
@testable import AppFeature

struct ScreenGuideActPanelTests {
    @MainActor @Test func thePanelGivesUpTheKeyboard() {
        let panel = ScreenGuidePanel()
        #expect(panel.canBecomeKey)
        panel.takesKeyboard = false
        #expect(!panel.canBecomeKey)
    }

    /// An app that a run opens may come forward in any Space, and OnlySwitch itself is never active then.
    @MainActor @Test func thePanelStaysAboveOtherAppsInEverySpace() {
        let panel = ScreenGuidePanel()
        #expect(panel.level > .normal && !panel.hidesOnDeactivate)
        #expect(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
    }

    @MainActor @Test func losingTheKeyboardIsReported() {
        let panel = ScreenGuidePanel()
        var losses = 0
        panel.onKeyboardLost = { losses += 1 }
        panel.resignKey()
        #expect(losses == 1)
    }
}
