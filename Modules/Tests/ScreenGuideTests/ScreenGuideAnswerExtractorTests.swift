import Foundation
import Testing
@testable import ScreenGuide

struct ScreenGuideAnswerExtractorTests {
    private func extract(_ pieces: [String]) -> ScreenGuideAnswerExtractor {
        var extractor = ScreenGuideAnswerExtractor()
        for piece in pieces { extractor.append(piece) }
        return extractor
    }

    private func scalars(_ text: String) -> [String] { text.unicodeScalars.map { String($0) } }

    @Test(arguments: [
        #"{"answer":"Click \"OK\" \\ \/ then\nwait.\t\u00e9 \ud83d\ude00 👩‍💻"}"#,
        #"```json\#n{ "answer" : "Hi" , "target": {"label": "x"}}\#n```"#,
        #"Sure, here it is: {"target":{"label":"a","answer":"no","box":{"x":1}},"actions":[{"id":"}\"]"}],"act":false,"n":-1.5e3,"z":null,"answer":"Yes"}"#,
        #"{"\u0061nswer":"Escaped key"}"#,
        "{\"answer\":\"e\u{301}\u{301} 打开设置。\"}",
    ])
    func agreesWithTheParserHoweverTheReplyIsCut(reply: String) throws {
        let answer = try ScreenGuideReplyParser.parse(reply).answer
        #expect(ScreenGuideReplyParser.partialAnswer(extract([reply]).answer) == answer)
        #expect(extract(scalars(reply)) == extract([reply]))
        #expect(extract([reply]).isComplete)
    }

    @Test func theTextOnlyGrows() {
        var extractor = ScreenGuideAnswerExtractor()
        var last = ""
        for piece in scalars(#"{"answer":"  One\r\n\u200btwo \ud83d\ude00 three","target":null}"#) {
            extractor.append(piece)
            let shown = ScreenGuideReplyParser.partialAnswer(extractor.answer)
            #expect(shown.unicodeScalars.starts(with: last.unicodeScalars))
            last = shown
        }
        #expect(last == "One\ntwo 😀 three")
    }

    @Test(arguments: [
        "Plain text without JSON", "{\"target\":{\"answer\":\"nested\"}", "{\"actions\":[{\"answer\":\"nested\"}]", "{answer:\"x\"}",
        "{\"answer\":[\"list\"]}", "{\"note\":\"\\\"answer\\\":\\\"x\\\"\"", "{} \"answer\":\"x\"", "",
    ])
    func showsNothingThatIsNotClearlyTheAnswer(reply: String) {
        #expect(extract([reply]).answer.isEmpty && extract(scalars(reply)).answer.isEmpty)
    }

    @Test(arguments: [#"{"answer":"ab\ud83dcd"}"#, #"{"answer":"ab\ude00"}"#, #"{"answer":"ab\x"}"#, #"{"answer":"ab\u12G4"}"#, #"{"answer":"ab\ud83d\n"}"#])
    func stopsAtInvalidText(reply: String) {
        let result = extract([reply])
        #expect(result.answer == "ab" && !result.isComplete)
        #expect(throws: ScreenGuideFailure.badReply) { try ScreenGuideReplyParser.parse(reply) }
    }

    @Test func anUnfinishedAnswerIsNotComplete() {
        let result = extract([#"{"answer":"Open the \"#])
        #expect(result.answer == "Open the " && !result.isComplete)
    }

    @Test func invisibleCharactersAreLeftOutOfAnswers() throws {
        let reply = try ScreenGuideReplyParser.parse("{\"answer\":\" a\u{202E}b\u{200B}\\n\\nc 👩‍💻 \"}")
        #expect(reply.answer == "ab\n\nc 👩‍💻")
        #expect(throws: ScreenGuideFailure.badReply) { try ScreenGuideReplyParser.parse("\u{200B}") }
    }
}
