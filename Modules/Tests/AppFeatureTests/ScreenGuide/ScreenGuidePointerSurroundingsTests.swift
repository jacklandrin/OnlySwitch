import CoreGraphics
import Foundation
import ScreenGuide
import Testing
@testable import AppFeature

/// What lies on top, and what the panel does while the pointer is used.
struct ScreenGuidePointerSurroundingsTests {
    private func window(
        _ id: Int, pid: Int, x: Int = 0, width: Int = 400, layer: Int = 0, alpha: Double = 1, owner: String = "App"
    ) -> [String: Any] {
        [
            kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
            kCGWindowAlpha as String: alpha, kCGWindowOwnerName as String: owner,
            kCGWindowBounds as String: ["X": x, "Y": 0, "Width": width, "Height": 300],
        ]
    }

    private func owners(_ windows: [[String: Any]], passing: Set<CGWindowID> = []) -> [pid_t?] {
        ScreenGuideWindows.owners(at: [CGPoint(x: 50, y: 50), CGPoint(x: 350, y: 50), CGPoint(x: 900, y: 50)], passing: passing, in: windows)
    }

    @Test func theTopmostWindowAtEachPlaceCounts() {
        #expect(owners([window(1, pid: 9, width: 100), window(2, pid: 5)]) == [9, 5, nil])
        #expect(owners([window(1, pid: 9, width: 100, alpha: 0), window(2, pid: 5)]) == [5, 5, nil])
        // Another app's menu or floating window, whatever its level.
        #expect(owners([window(1, pid: 9, x: 300, layer: 101), window(2, pid: 5)]) == [5, 9, nil])
    }

    @Test func ownWindowsCountUnlessTheyLetTheMouseThrough() {
        let windows = [window(1, pid: 1, width: 100, layer: 3), window(2, pid: 5)]
        #expect(owners(windows) == [1, 5, nil])
        #expect(owners(windows, passing: [1]) == [5, 5, nil])
    }

    /// Its window covers the whole display on some versions of macOS.
    @Test func thePointersOwnWindowDoesNotCount() {
        let high = Int(CGWindowLevelForKey(.cursorWindow))
        #expect(owners([window(1, pid: 9, layer: high, owner: "Window Server"), window(2, pid: 5)]) == [5, 5, nil])
        #expect(owners([window(1, pid: 9, layer: high), window(2, pid: 5)]) == [9, 9, nil])
        #expect(owners([window(1, pid: 9, layer: 24, owner: "Window Server"), window(2, pid: 5)]) == [9, 9, nil])
    }

    /// It covers the display, but takes clicks only on the Dock itself.
    @Test func theDocksWindowCountsOnlyOnTheDock() {
        let layer = Int(CGWindowLevelForKey(.dockWindow))
        let display = CGRect(x: 0, y: 0, width: 400, height: 300)
        func owner(_ dock: [String: Any], _ y: CGFloat) -> pid_t?? {
            ScreenGuideWindows.owners(
                at: [CGPoint(x: 50, y: y)], passing: [], dock: 9, free: [CGRect(x: 0, y: 30, width: 400, height: 200)],
                displays: [display], in: [dock, window(2, pid: 5)]
            ).first
        }
        let dock = window(1, pid: 9, layer: layer)
        #expect(owner(dock, 100) == .some(5) && owner(dock, 280) == .some(9))
        // The bar alone, another app, and another window of the Dock.
        #expect(owner(window(1, pid: 9, width: 200, layer: layer), 100) == .some(9))
        #expect(owner(window(1, pid: 8, layer: layer), 100) == .some(8) && owner(window(1, pid: 9, layer: 0), 100) == .some(9))
    }

    @Test func duringARunOnlyTypingBringsTheKeyboardToThePanel() {
        var state = ScreenGuideFeature.State()
        #expect(state.wantsKeyboard)
        state.phase = .answered("A")
        #expect(!state.wantsKeyboard)
        var act = ScreenGuideActFeature.State(
            context: ScreenGuideContext(pid: 42, appName: "A", windowID: 7, displayID: 1), goal: "Q"
        )
        act.stage = .looking
        state.act = act
        state.interjection = ScreenGuideInterjection()
        #expect(!state.takesKeyboard && !state.wantsKeyboard)
        state.interjection?.isTyping = true
        #expect(state.takesKeyboard && state.wantsKeyboard)
        state.interjection?.isTyping = false
        #expect(!state.takesKeyboard && !state.wantsKeyboard)
    }

    @Test func thePanelStepsAsideOnlyWhileThePointerIsUsed() {
        let context = ScreenGuideContext(pid: 42, appName: "A", windowID: 7, displayID: 1)
        func uses(_ stage: ScreenGuideActFeature.Stage?) -> Bool {
            var state = ScreenGuideFeature.State()
            state.act = stage.map { stage in
                var act = ScreenGuideActFeature.State(context: context, goal: "Q")
                act.stage = stage
                return act
            }
            return state.usesPointer
        }
        func step(_ operation: ScreenGuideOperation) -> ScreenGuideStep {
            ScreenGuideStep(
                generation: 1, elementID: 0, operation: operation, facts: ScreenGuideElementFacts(pid: 42, role: "", frame: .zero)
            )
        }
        let place = ScreenGuidePoint(x: 1, y: 1)
        for operation in [ScreenGuideOperation.click(place, count: 1), .draw([[place]])] {
            #expect(uses(.performing(step(operation))))
            // Confirm and Stop must be clickable.
            for stage in [ScreenGuideActFeature.Stage.confirming(step(operation), []), .previewing(step(operation)), .handingOver(step(operation), .deletes)] {
                #expect(!uses(stage))
            }
        }
        #expect(uses(.performing(step(.page(up: false)))))
        var instant = ScreenGuideFeature.State()
        instant.isScrolling = true
        #expect(!instant.usesPointer)
        instant.phase = .thinking
        #expect(instant.usesPointer)
        for stage in [nil, .offered, .looking, .performing(step(.press)), .finished(.userTookOver)] as [ScreenGuideActFeature.Stage?] {
            #expect(!uses(stage))
        }
    }
}
