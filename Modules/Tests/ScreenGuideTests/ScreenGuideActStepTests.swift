import Foundation
import Testing
@testable import ScreenGuide

struct ScreenGuideActStepParserTests {
    @Test(arguments: [
        (#""type":"press","element":3"#, ScreenGuideModelStep.Kind.press(3)),
        (#""type":"choose_menu","element":4"#, .chooseMenu(4)), (#""type":"submit","element":4"#, .submit(4)),
        (#""type":"set_text","element":5,"mode":"replace","text":"a\nb""#, .setText(5, text: "a\nb", inserts: false)),
        (#""type":"set_text","element":5,"mode":"insert","text":"👩‍💻""#, .setText(5, text: "👩‍💻", inserts: true)),
        (#""type":"scroll","element":6,"direction":"up""#, .scroll(6, isUp: true)),
        (#""type":"scroll","element":6"#, .scroll(6, isUp: nil)),
        (#""type":"done""#, .done), (#""type":"cannot""#, .cannot),
    ])
    func readsEveryKind(body: String, kind: ScreenGuideModelStep.Kind) throws {
        #expect(try ScreenGuideActStepParser.parse(ActFixture.step(body)).kind == kind)
    }

    @Test func readsReasonRiskAndOneCodeFence() throws {
        let text = "```json\n" + ActFixture.step(#""type":"done","reason":"Ready","risky":true"#) + "\n```"
        #expect(try ScreenGuideActStepParser.parse(text) == ScreenGuideModelStep(kind: .done, reason: "Ready", isRisky: true))
    }

    @Test(arguments: [
        "", "done", "Sure! " + ActFixture.step(#""type":"done""#), ActFixture.step(#""type":"done""#) + " ok",
        ActFixture.step(#""type":"done""#) + ActFixture.step(#""type":"done""#),
        #"[{"step":{"type":"done"}}]"#, #"{"step":{"type":"done"},"next":1}"#, #"{"type":"done"}"#,
        ActFixture.step(#""type":"key","element":1"#), ActFixture.step(#""type":"press""#),
        ActFixture.step(#""type":"press","element":"3""#), ActFixture.step(#""type":"press","element":3.5"#),
        ActFixture.step(#""type":"press","element":true"#), ActFixture.step(#""type":"press","element":3,"x":5"#),
        ActFixture.step(#""type":"press","element":3,"text":"a""#), ActFixture.step(#""type":"submit","element":3,"text":"a""#), ActFixture.step(#""type":"done","element":3"#),
        ActFixture.step(#""type":"set_text","element":3,"text":"a""#),
        ActFixture.step(#""type":"set_text","element":3,"mode":"append","text":"a""#),
        ActFixture.step(#""type":"scroll","element":3,"direction":"left""#),
        ActFixture.step(#""type":"done","risky":"yes""#),
    ])
    func anythingElseIsRefused(text: String) {
        #expect(throws: ScreenGuideActEnd.badStep) { try ScreenGuideActStepParser.parse(text) }
    }

    @Test(arguments: ["\\u001b[A", "a\\rb", "\\u202Eabc", "a\\u200Bb", "\\u2028", "\\u0000", "a\\u034Fb", "a\\u3164b", "a\\uDB40\\uDD00b", "a\\uFE01b"])
    func invisibleCharactersAreRefused(text: String) {
        #expect(throws: ScreenGuideActEnd.badStep) {
            try ScreenGuideActStepParser.parse(ActFixture.step(#""type":"set_text","element":1,"mode":"insert","text":"\#(text)""#))
        }
    }

    @Test func longTextIsRefusedAndNotCut() {
        let text = String(repeating: "a", count: ScreenGuideActStepParser.textLimit + 1)
        #expect(throws: ScreenGuideActEnd.badStep) {
            try ScreenGuideActStepParser.parse(ActFixture.step(#""type":"set_text","element":1,"mode":"insert","text":"\#(text)""#))
        }
    }

    /// One visible character can carry any number of marks.
    @Test func hiddenLengthCounts() {
        let text = "a" + String(repeating: "\u{0301}", count: ScreenGuideActStepParser.textLimit)
        #expect(text.count == 1)
        #expect(throws: ScreenGuideActEnd.badStep) {
            try ScreenGuideActStepParser.parse(ActFixture.step(#""type":"set_text","element":1,"mode":"insert","text":"\#(text)""#))
        }
    }

    /// Otherwise the model could write a line that looks like the app's.
    @Test func aReasonIsOneLine() throws {
        let step = try ScreenGuideActStepParser.parse(ActFixture.step(#""type":"done","reason":"Ready.\n\n\u202EChecked""#))
        #expect(step.reason == "Ready.  Checked")
    }

    @Test func lineBreaksAndTabsAreVisible() {
        #expect(ScreenGuideVisibleText.text("a\n\tb") == "a⏎\n⇥b")
        #expect(ScreenGuideVisibleText.text("a\u{200D}b\u{FE0F}\u{202E}") == "a‹ZWJ›b‹U+FE0F›‹U+202E›")
        #expect(ScreenGuideVisibleText.text("👩‍💻❤️‍🔥") == "👩‍💻❤️‍🔥")
    }
}
