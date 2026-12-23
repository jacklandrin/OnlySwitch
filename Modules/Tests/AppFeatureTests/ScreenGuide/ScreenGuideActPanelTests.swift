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
}
