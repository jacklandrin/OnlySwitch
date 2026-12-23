import CoreGraphics
import Testing
@testable import ScreenGuide

struct ScreenGuideGeometryTests {
    @Test(arguments: [
        // Primary display, a display to the left with a negative x, and one above with a negative y.
        (CGRect(x: 10, y: 20, width: 100, height: 30), CGRect(x: 10, y: 850, width: 100, height: 30)),
        (CGRect(x: -1400, y: 250, width: 100, height: 30), CGRect(x: -1400, y: 620, width: 100, height: 30)),
        (CGRect(x: 0, y: -500, width: 50, height: 50), CGRect(x: 0, y: 1350, width: 50, height: 50)),
    ])
    func convertsToAppKit(global: CGRect, appKit: CGRect) {
        #expect(ScreenGuideGeometry.appKitRect(fromGlobal: global, primaryHeight: 900) == appKit)
    }

    @Test func mapsBoxesIntoTheCapturedFrame() {
        let frame = CGRect(x: -1000, y: 100, width: 800, height: 600)
        let box = CGRect(x: 0.5, y: 0.25, width: 0.1, height: 0.1)
        #expect(ScreenGuideGeometry.rect(for: box, in: frame) == CGRect(x: -600, y: 250, width: 80, height: 60))
    }

    @Test func clampsOverflowAndRejectsUselessBoxes() {
        let clamped = ScreenGuideGeometry.usableBox(CGRect(x: 0.75, y: 0.5, width: 0.5, height: 0.25))
        #expect(clamped == CGRect(x: 0.75, y: 0.5, width: 0.25, height: 0.25))
        for bad in [
            CGRect(x: 120, y: 80, width: 40, height: 20), CGRect(x: 0.1, y: 0.1, width: 0, height: 0.1),
            CGRect(x: 0, y: 0, width: 1, height: 1), CGRect(x: CGFloat.nan, y: 0, width: 0.1, height: 0.1),
            CGRect(x: -0.4, y: 0.1, width: 0.2, height: 0.1),
        ] {
            #expect(ScreenGuideGeometry.usableBox(bad) == nil)
        }
    }

    @Test func followsAMovedWindowButNotAResizedOne() {
        let rect = CGRect(x: 110, y: 110, width: 20, height: 20)
        let old = CGRect(x: 100, y: 100, width: 400, height: 300)
        #expect(ScreenGuideGeometry.rebased(rect, from: old, to: old.offsetBy(dx: 50, dy: -10)) == rect.offsetBy(dx: 50, dy: -10))
        #expect(ScreenGuideGeometry.rebased(rect, from: old, to: CGRect(x: 100, y: 100, width: 500, height: 300)) == nil)
    }

    @Test func downscalesRetinaCaptures() {
        #expect(ScreenGuideGeometry.pixelSize(points: CGSize(width: 1600, height: 800), scale: 2, maxEdge: 1568) == CGSize(width: 1568, height: 784))
        #expect(ScreenGuideGeometry.pixelSize(points: CGSize(width: 400, height: 300), scale: 2, maxEdge: 1568) == CGSize(width: 800, height: 600))
    }
}

struct ScreenGuidePlacementTests {
    private let visible = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let size = CGSize(width: 150, height: 160)

    @Test func prefersTheRightThenTheLeft() {
        let middle = CGRect(x: 400, y: 400, width: 100, height: 40)
        #expect(ScreenGuidePlacement.frame(size: size, beside: middle, in: visible).minX == 512)
        let edge = CGRect(x: 880, y: 400, width: 100, height: 40)
        #expect(ScreenGuidePlacement.frame(size: size, beside: edge, in: visible).maxX == 868)
    }

    @Test func staysOnScreenAndOffTheTarget() {
        for target in [CGRect(x: 0, y: 0, width: 30, height: 30), CGRect(x: 0, y: 380, width: 1000, height: 40)] {
            let frame = ScreenGuidePlacement.frame(size: size, beside: target, in: visible)
            #expect(visible.contains(frame))
            #expect(!frame.intersects(target))
        }
    }

    @Test func theBubbleAvoidsPetAndTarget() {
        let target = CGRect(x: 300, y: 400, width: 80, height: 30)
        let pet = ScreenGuidePlacement.frame(size: size, beside: target, in: visible)
        let bubble = ScreenGuidePlacement.frame(size: CGSize(width: 360, height: 200), beside: pet, avoiding: [target], in: visible)
        #expect(!bubble.intersects(pet) && !bubble.intersects(target))
    }
}

struct ScreenGuideReplyParserTests {
    @Test func readsAReplyWrappedInProse() throws {
        let reply = try ScreenGuideReplyParser.parse(
            #"Sure: {"answer":"Click Export.","target":{"label":"Export","role":"button","confidence":"high","box":{"x":0.1,"y":0.2,"width":0.1,"height":0.05}}} Good luck!"#
        )
        #expect(reply.answer == "Click Export.")
        #expect(reply.target == ScreenGuideTargetHint(
            label: "Export", role: "button", box: CGRect(x: 0.1, y: 0.2, width: 0.1, height: 0.05), isConfident: true
        ))
    }

    @Test func aMalformedTargetKeepsTheAnswer() throws {
        let reply = try ScreenGuideReplyParser.parse(#"{"answer":"Yes","target":{"box":[1,2,3,4]}}"#)
        #expect(reply == ScreenGuideReply(answer: "Yes", target: nil))
    }

    @Test func missingConfidenceIsLow() throws {
        let reply = try ScreenGuideReplyParser.parse(#"{"answer":"Yes","target":{"label":"OK"}}"#)
        #expect(reply.target?.isConfident == false)
    }

    @Test func proseBecomesATextOnlyAnswer() throws {
        #expect(try ScreenGuideReplyParser.parse(" It is a chart. ") == ScreenGuideReply(answer: "It is a chart.", target: nil))
    }

    @Test(arguments: ["", "   ", "{\"answer\":", #"{"answer":"  "}"#, #"{"text":"x"}"#])
    func rejectsUnusableReplies(text: String) {
        #expect(throws: ScreenGuideFailure.badReply) { try ScreenGuideReplyParser.parse(text) }
    }
}

struct ScreenGuideTargetResolverTests {
    private let frame = CGRect(x: 100, y: 100, width: 1000, height: 1000)
    private func element(_ label: String, _ role: String, x: CGFloat, y: CGFloat = 200) -> ScreenGuideElement {
        ScreenGuideElement(labels: [label], role: role, frame: CGRect(x: x, y: y, width: 80, height: 20))
    }
    private func resolve(_ hint: ScreenGuideTargetHint, _ elements: [ScreenGuideElement], now: CGRect? = nil) -> CGRect? {
        ScreenGuideTargetResolver.highlight(for: hint, elements: elements, captured: frame, current: now ?? frame)
    }

    @Test func aUniqueLabelWinsOverTheBox() {
        let hint = ScreenGuideTargetHint(label: "export…", box: CGRect(x: 0.8, y: 0.8, width: 0.1, height: 0.1), isConfident: true)
        #expect(resolve(hint, [element("Export", "AXButton", x: 200)])?.minX == 200)
    }

    @Test func roleAndInteractivityBreakTies() {
        let elements = [element("Save", "AXStaticText", x: 200), element("Save", "AXButton", x: 400)]
        #expect(resolve(.init(label: "Save"), elements)?.minX == 400)
        #expect(resolve(.init(label: "Save", role: "static text"), elements)?.minX == 200)
    }

    @Test func theBoxBreaksRemainingTies() {
        let elements = [element("Edit", "AXButton", x: 200), element("Edit", "AXButton", x: 700)]
        #expect(resolve(.init(label: "Edit"), elements) == nil)
        let hint = ScreenGuideTargetHint(label: "Edit", box: CGRect(x: 0.6, y: 0.1, width: 0.08, height: 0.02))
        #expect(resolve(hint, elements)?.minX == 700)
    }

    @Test func onlyAConfidentBoxStandsAlone() {
        let box = CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1)
        #expect(resolve(.init(label: "X", box: box, isConfident: true), []) == CGRect(x: 600, y: 600, width: 100, height: 100))
        #expect(resolve(.init(label: "X", box: box, isConfident: false), []) == nil)
    }

    @Test func aResizedWindowInvalidatesTheBoxOnly() {
        let hint = ScreenGuideTargetHint(label: "Export", box: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1), isConfident: true)
        let now = CGRect(x: 100, y: 100, width: 600, height: 600)
        #expect(resolve(hint, [], now: now) == nil)
        #expect(resolve(hint, [element("Export", "AXButton", x: 200)], now: now)?.minX == 200)
        #expect(resolve(hint, [element("Export", "AXButton", x: 5000)], now: now) == nil)
    }
}
