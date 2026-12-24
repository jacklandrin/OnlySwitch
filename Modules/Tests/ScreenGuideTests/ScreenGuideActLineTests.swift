import Foundation
import Testing
@testable import ScreenGuide

/// Divides a reply into lines while it arrives. A line that is handed out too early could be run although it is wrong.
struct ScreenGuideActLineSplitterTests {
    private static let one = ActFixture.step(#""type":"press","element":1"#)
    private static let two = ActFixture.step(#""type":"press","element":2"#)
    private static let pretty = "{\n  \"step\": {\n    \"type\": \"press\",\n\n    \"element\": 1\n  }\n}"

    private func split(_ pieces: [String]) -> [String] {
        var splitter = ScreenGuideActLineSplitter()
        var items = pieces.flatMap { splitter.append($0) }
        items += splitter.finish()
        return items
    }

    private func trimmed(_ items: [String]) -> [String] { items.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }

    private static let replies: [(text: String, items: [String])] = [
        ("", []),
        ("\n \n\r\n", []),
        (one, [one]),
        (one + "\n" + two + "\n", [one, two]),
        (one + "\n\n  \n" + two, [one, two]),
        (one + "\r\n" + two + "\r\n", [one, two]),
        (pretty + "\n" + two, [pretty, two]),
        (pretty.replacing("\n", with: "\r\n") + "\r\n" + two, [pretty.replacing("\n", with: "\r\n"), two]),
        // Fences around the whole reply.
        ("```json\n" + one + "\n" + two + "\n```\n", [one, two]),
        ("\n```\r\n" + one + "\r\n```", [one]),
        ("```json\n" + pretty + "\n```", [pretty]),
        // Only one of them, and only around it.
        (one + "\n```\n", [one, "```"]),
        ("```\n" + one + "\n```\n```", [one, "```"]),
        ("```json\n" + one + "\n```\nDone!", [one, "Done!"]),
        ("```swift\n" + one, ["```swift", one]),
        // Rubbish stays where it is.
        ("Sure:\n" + one, ["Sure:", one]),
        ("Sure:\n```json\n" + one + "\n" + two + "\n```\n", ["Sure:", one, two]),
        ("Sure: " + one + "\n" + two, ["Sure: " + one, two]),
        (one + " ok\n" + two, [one + " ok", two]),
        (one + two + "\n", [one + two]),
        (one + "}\n" + two, [one + "}", two]),
        // An object that is never closed takes the rest with it.
        (#"{"step":{"type":"press""# + "\n" + two, [#"{"step":{"type":"press""# + "\n" + two]),
        // Braces, quotes and line breaks inside text.
        (text("}{") + "\n" + two, [text("}{"), two]),
        (text(#"a\"}\n{"#) + "\n" + two, [text(#"a\"}\n{"#), two]),
        (text(#"\\"#) + "\n" + two, [text(#"\\"#), two]),
        (text(#"\u007d\u0022"#) + "\n" + two, [text(#"\u007d\u0022"#), two]),
        // A mark joins the quote before it, and "👩‍💻" is five scalars.
        (text("\u{0301}}a") + "\n" + two, [text("\u{0301}}a"), two]),
        (text("👩‍💻}") + "\n" + two, [text("👩‍💻}"), two]),
        // A quote outside an object opens nothing.
        ("He said \"\n" + one, ["He said \"", one]),
    ]

    private static func text(_ text: String) -> String {
        ActFixture.step(#""type":"set_text","element":1,"mode":"insert","text":"\#(text)""#)
    }

    @Test(arguments: replies.indices)
    func dividesAReply(index: Int) {
        let (text, items) = Self.replies[index]
        #expect(trimmed(split([text])) == items)
    }

    /// The network divides a reply anywhere, also inside an escape and between "\r" and "\n".
    @Test(arguments: replies.indices)
    func itDoesNotMatterWhereTheTextWasDivided(index: Int) {
        let text = Self.replies[index].text
        let whole = split([text])
        let scalars = Array(text.unicodeScalars)
        func string(_ part: some Sequence<Unicode.Scalar>) -> String { String(String.UnicodeScalarView(part)) }
        #expect(split(scalars.map { string([$0]) }) == whole)
        for cut in 0...scalars.count {
            #expect(split([string(scalars[..<cut]), "", string(scalars[cut...])]) == whole, "Divided at \(cut)")
        }
    }

    @Test func aLineIsNotHandedOutAtItsClosingBrace() {
        var splitter = ScreenGuideActLineSplitter()
        #expect(splitter.append(Self.one).isEmpty)
        #expect(splitter.append(" ").isEmpty)
        #expect(trimmed(splitter.append("ok\n")) == [Self.one + " ok"])
        #expect(splitter.append(Self.two).isEmpty)
        #expect(trimmed(splitter.append("\n")) == [Self.two])
        #expect(splitter.append(Self.one).isEmpty)
        #expect(trimmed(splitter.finish()) == [Self.one])
        #expect(splitter.finish().isEmpty)
    }

    @Test func aLineBreakInsideAnObjectHandsOutNothing() {
        var splitter = ScreenGuideActLineSplitter()
        #expect(splitter.append(String(Self.pretty.dropLast())).isEmpty)
        #expect(splitter.append("}").isEmpty)
        #expect(trimmed(splitter.append("\n")) == [Self.pretty])
    }

    private static let oldForms: [String] = [
        one, " \n\(one)\n ", pretty, "```\(one)```", "```json\(one)```", "```json \(one)```", "```json\n\(one)\n```",
        "```\n\(pretty)\n```", "```json\n\(one)```", "```json \(one)\n```", "```json \(pretty)\n```\n",
    ]

    /// What `parse` accepted as a whole reply before there were several lines.
    @Test(arguments: oldForms)
    func theFormsOfASingleStepStayValid(reply: String) throws {
        let old = try ScreenGuideActStepParser.parse(reply)
        #expect(try split([reply]).map { try ScreenGuideActStepParser.parseLine($0) } == [.step(old)])
    }

    private static let rubbish: [String] = [
        "Sure: \(one)", "\(one) ok", "\(one)\(two)", "\(one)}", "[\(one)]", "\(one),", #"{"step":{"type":"press","element":1}"#,
    ]

    /// The splitter repairs nothing: whatever is wrong with a line still fails.
    @Test(arguments: rubbish)
    func rubbishStillFails(line: String) {
        for item in split([line + "\n"]) {
            #expect(throws: ScreenGuideActEnd.badStep) { try ScreenGuideActStepParser.parseLine(item) }
        }
        #expect(split([line + "\n"]).isEmpty == false)
    }
}

struct ScreenGuideActLineParserTests {
    @Test(arguments: [#"{"need":"screenshot"}"#, " { \"need\" : \"screenshot\" }\n", "```json\n{\"need\":\"screenshot\"}\n```"])
    func readsTheRequestForAPicture(line: String) throws {
        #expect(try ScreenGuideActStepParser.parseLine(line) == .needsPicture)
    }

    @Test(arguments: [
        #"{"need":"Screenshot"}"#, #"{"need":"screenshot "}"#, #"{"need":"screen"}"#, #"{"need":""}"#, #"{"need":true}"#,
        #"{"need":["screenshot"]}"#, #"{"need":null}"#, #"{"Need":"screenshot"}"#, #"{"needs":"screenshot"}"#,
        #"{"need":"screenshot","reason":"R"}"#, #"{"need":{"type":"screenshot"}}"#, #"[{"need":"screenshot"}]"#,
        #"{"need":"screenshot","step":{"type":"done"}}"#, #"{"step":{"type":"done"},"need":"screenshot"}"#,
        #"{"step":{"need":"screenshot"}}"#, #"{"step":{"type":"need"}}"#, #"{"need":"screenshot"} ok"#,
        #"{"need":"screenshot"}{"need":"screenshot"}"#, #""screenshot""#, "{}", "",
    ])
    func nothingElseIsOne(line: String) {
        #expect(throws: ScreenGuideActEnd.badStep) { try ScreenGuideActStepParser.parseLine(line) }
    }

    @Test func aStepIsReadAsBefore() throws {
        let line = ActFixture.step(#""type":"press","element":3,"reason":"R","risky":true"#)
        #expect(try ScreenGuideActStepParser.parseLine(line) == .step(ScreenGuideModelStep(kind: .press(3), reason: "R", isRisky: true)))
        // Where only a step is allowed, a request for a picture is none.
        #expect(throws: ScreenGuideActEnd.badStep) { try ScreenGuideActStepParser.parse(ActWorld.need) }
    }

    @Test(arguments: [
        ActFixture.step(#""type":"press","element":3,"x":5"#), ActFixture.step(#""type":"press","element":"3""#),
        ActFixture.step(#""type":"set_text","element":1,"mode":"insert","text":"\u202Eabc""#), #"{"step":{"type":"done"},"next":1}"#,
    ])
    func aLineIsAsStrictAsAStep(line: String) {
        #expect(throws: ScreenGuideActEnd.badStep) { try ScreenGuideActStepParser.parseLine(line) }
    }
}
