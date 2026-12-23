import Testing
@testable import ScreenGuide

struct ScreenGuideSentenceSplitterTests {
    /// Gives the text one character at a time, as the slowest model would.
    private func split(_ text: String) -> (early: [String], rest: [String]) {
        var splitter = ScreenGuideSentenceSplitter()
        var early: [String] = [], shown = ""
        for character in text {
            shown.append(character)
            early += splitter.sentences(in: shown)
        }
        return (early, splitter.finish(text))
    }

    @Test func numbersStayWhole() {
        let result = split("Open version 3.5 now. Then press Save. Done")
        #expect(result.early == ["Open version 3.5 now.", "Then press Save."] && result.rest == ["Done"])
    }

    @Test func aSentenceWaitsUntilTheNextOneBegins() {
        var splitter = ScreenGuideSentenceSplitter()
        #expect(splitter.sentences(in: "It is version 3.").isEmpty)
        #expect(splitter.sentences(in: "It is version 3.5 of").isEmpty)
        #expect(splitter.finish("It is version 3.5 of Notes.") == ["It is version 3.5 of Notes."])
        #expect(splitter.finish("It is version 3.5 of Notes.").isEmpty)
    }

    @Test func chineseAndJapaneseSentencesNeedNoSpace() {
        #expect(split("打开系统设置。然后选择键盘！好了吗？").early == ["打开系统设置。", "然后选择键盘！", "好了吗？"])
        #expect(split("設定を開きます。次に「一般」を選びます。").early.count == 2)
    }

    @Test func linesAreSeparateAndBulletsAreSilent() {
        let result = split("Steps:\n- \n1. Open Mail\n2. Click New\n")
        #expect((result.early + result.rest).joined(separator: "|").contains("Open Mail"))
        #expect(!(result.early + result.rest).contains("-"))
    }

    @Test func aDifferentFinalAnswerIsNotStartedAgain() {
        var splitter = ScreenGuideSentenceSplitter()
        #expect(splitter.sentences(in: "Click Save. Then close") == ["Click Save."])
        #expect(splitter.finish("Click Export. Then close it.").isEmpty)
    }

    @Test func nothingIsLostOrRepeated() {
        let text = "Dr. Smith wrote this, e.g. in 2.0. \"Really?\" she asked… Yes! 👩‍💻 ok"
        let result = split(text)
        #expect((result.early + result.rest).joined().filter { !$0.isWhitespace } == text.filter { !$0.isWhitespace })
    }
}
