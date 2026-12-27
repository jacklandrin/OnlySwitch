import AppKit
import ComposableArchitecture
import Testing
@testable import AppFeature

@MainActor
struct OnlyControlWindowTests {
    // An inert store: the shared window's live one reacts to notifications that other tests post.
    private let window: NSWindow = OnlyControlWindow(store: Store(initialState: .init()) { EmptyReducer() })

    /// OnlySwitch launches as `.regular`, so a plain `NSWindow` never shows over another app's full-screen Space.
    @Test func theWindowIsANonactivatingPanel() {
        #expect(window is NSPanel)
        #expect(window.styleMask.contains(.nonactivatingPanel))
    }

    @Test func theWindowJoinsEverySpaceIncludingFullScreenOnes() {
        #expect(window.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
        #expect(window.collectionBehavior.contains(.fullScreenPrimary) == false)
    }

    @Test func theWindowStaysOpenWithoutActivationAndTakesTheKeyboard() {
        #expect(window.hidesOnDeactivate == false)
        #expect(window.canBecomeKey)
    }
}
