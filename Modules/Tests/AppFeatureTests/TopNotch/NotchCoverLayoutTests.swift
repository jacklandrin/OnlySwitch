import CoreGraphics
import Testing
@testable import AppFeature

struct NotchCoverLayoutTests {
    private let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test("Notched screen: covers the safe-area strip at the top")
    func notchedScreen() {
        let rect = NotchCoverLayout.coverFrame(screenFrame: frame, safeAreaTop: 32, visibleFrameMaxY: 950,
                                               fallbackHeight: 24, allowsNotchlessScreens: false)
        #expect(rect == CGRect(x: 0, y: 950, width: 1512, height: 32))
    }

    @Test("Notch-less screen is skipped in release")
    func notchlessRelease() {
        let rect = NotchCoverLayout.coverFrame(screenFrame: frame, safeAreaTop: 0, visibleFrameMaxY: 958,
                                               fallbackHeight: 24, allowsNotchlessScreens: false)
        #expect(rect == nil)
    }

    @Test("Notch-less screen in debug uses the menu bar height")
    func notchlessDebug() {
        let rect = NotchCoverLayout.coverFrame(screenFrame: frame, safeAreaTop: 0, visibleFrameMaxY: 957,
                                               fallbackHeight: 24, allowsNotchlessScreens: true)
        #expect(rect == CGRect(x: 0, y: 957, width: 1512, height: 25))
    }

    @Test("Auto-hidden menu bar falls back to the status bar thickness")
    func autoHiddenMenuBar() {
        let rect = NotchCoverLayout.coverFrame(screenFrame: frame, safeAreaTop: 0, visibleFrameMaxY: 982,
                                               fallbackHeight: 24, allowsNotchlessScreens: true)
        #expect(rect == CGRect(x: 0, y: 958, width: 1512, height: 24))
    }

    @Test("Secondary screen keeps its global origin")
    func secondaryScreenOrigin() {
        let secondary = CGRect(x: 1512, y: -200, width: 1920, height: 1080)
        let rect = NotchCoverLayout.coverFrame(screenFrame: secondary, safeAreaTop: 38, visibleFrameMaxY: 842,
                                               fallbackHeight: 24, allowsNotchlessScreens: false)
        #expect(rect == CGRect(x: 1512, y: 842, width: 1920, height: 38))
    }
}
