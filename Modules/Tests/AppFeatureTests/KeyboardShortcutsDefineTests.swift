import KeyboardShortcuts
import Testing
@testable import AppFeature

struct KeyboardShortcutsDefineTests {
    @Test func holdingToTalkHasAShortcutFromTheStart() {
        #expect(KeyboardShortcuts.Name.talkAboutScreen.initialShortcut == .init(.s, modifiers: .control))
        #expect(KeyboardShortcuts.Name.askAboutScreen.initialShortcut == nil)
    }
}
