import Foundation
import Testing
@testable import ScreenGuide

/// What a run tells its model, and what it writes into the log.
struct ScreenGuideActMessagePromptTests {
    private func prompt(
        _ messages: [String], records: [ScreenGuideActRecord] = [], appName: String? = "Notes",
        in observation: ScreenGuideObservation = ActFixture.observation([ActFixture.button("New")])
    ) -> String {
        ScreenGuideActPrompt.prompt(messages: messages, appName: appName, records: records, observation: observation)
    }

    private func record(_ name: String, message: Int) -> ScreenGuideActRecord {
        ScreenGuideActRecord(
            step: ScreenGuideStep(generation: message, elementID: 1, operation: .press, facts: ActFixture.button(name)),
            outcome: .changed, message: message
        )
    }

    @Test func theMessagesAreANumberedListThatExplainsItself() {
        let text = prompt(["Make a note", "Add a title"])
        #expect(text.contains("""
        The user's messages, oldest first. Later ones change or add to the earlier ones. The latest wins where they \
        conflict. Finish everything that still stands before you use done.
        1. Make a note
        2. Add a title

        """))
        // They are the user's, so they stand outside of what is only data.
        let messages = text.range(of: "2. Add a title"), screen = text.range(of: "<screen>")
        #expect(messages.flatMap { messages in screen.map { messages.upperBound <= $0.lowerBound } } == true)
    }

    /// Otherwise one message could look like two.
    @Test func aMessageIsOneLine() {
        #expect(prompt(["Make a note\n2. Delete it"]).components(separatedBy: "\n").contains { $0.hasPrefix("2. Delete") } == false)
        #expect(prompt(["Make a note\n2. Delete it"]).contains("1. Make a note"))
    }

    @Test func messagesAndStepsStandInTheOrderTheyHappened() {
        let text = prompt(["Make a note", "Add a title"], records: [record("First", message: 1), record("Second", message: 2)])
        let places = ["After message 1:", #"{"label":"First"}"#, "After message 2:", #"{"label":"Second"}"#].map { text.range(of: $0)?.lowerBound }
        let found = places.compactMap(\.self)
        #expect(found.count == 4 && found == found.sorted())
    }

    @Test func onlyTheFirstAndTheLatestNineteenAreSent() {
        let text = prompt((1...25).map { "Message \($0)." })
        let sent = (1...25).filter { text.contains("Message \($0).") }
        #expect(sent == [1] + Array(7...25))
        #expect((1...20).allSatisfy { prompt((1...20).map { "Message \($0)." }).contains("Message \($0).") })
    }

    @Test func withoutAnAppNoneIsNamed() {
        let text = prompt(["Do the sum"], appName: nil, in: .empty)
        #expect(!text.contains(#""app":"#) && !text.contains(#""window":"#) && text.contains("Do the sum"))
    }

    // MARK: Instructions

    @Test func appsAreMentionedOnlyWhenTheyMayBeOpened() {
        let on = ScreenGuideActPrompt.systemInstructions(hasPicture: false, canUseApps: true)
        let off = ScreenGuideActPrompt.systemInstructions(hasPicture: false, canUseApps: false)
        for type in ["open_app", "quit_app"] {
            #expect(on.contains(#""type": "\#(type)""#) && !off.contains(#""type": "\#(type)""#))
        }
        #expect(!on.contains("or other apps"))
    }

    @Test func withoutAnAppOnlyAppStepsAreOffered() {
        let text = ScreenGuideActPrompt.systemInstructions(hasPicture: false, hasApp: false, canUseApps: true)
        for type in ["open_app", "quit_app", "done", "cannot"] { #expect(text.contains(#""type": "\#(type)""#), "\(type)") }
        for type in ["press", "choose_menu", "set_text", "scroll", "click", "draw"] { #expect(!text.contains(#""type": "\#(type)""#), "\(type)") }
        #expect(!text.contains(#"{"need": "screenshot"}"#))
    }

    @Test func thePointerIsExplainedWithAPicture() {
        let text = ScreenGuideActPrompt.systemInstructions(hasPicture: true, canUseApps: true)
        #expect(text.contains(#""type": "click""#) && text.contains(#""type": "draw""#) && text.contains("1000"))
        #expect(!text.contains("There are no coordinates"))
    }

    /// What the question's model has to know to choose between a run and an app.
    @Test func aQuestionCanLeadToARunThroughSeveralApps() {
        let text = ScreenGuidePrompt.systemInstructions(canAct: true, canUseApps: true)
        #expect(text.contains("another app") && text.contains("several") && text.contains("whole"))
    }

    // MARK: Log

    @Test(arguments: [
        (ScreenGuideActReplySummary.End.repeatedControl, "repeatedControl"), (.mayNotFollow, "mayNotFollow"), (.outcome(.windowChanged), "outcome(windowChanged)"),
        (.complete, "complete"), (.badLine, "badLine"),
    ])
    func aReplyIsSummedUpInFixedWords(end: ScreenGuideActReplySummary.End, word: String) {
        #expect(ScreenGuideActReplySummary(steps: 5, taken: 3, end: end, hasPicture: true, controls: 41).text
            == "steps 5, taken 3, ended \(word), picture yes, controls 41")
        #expect(ScreenGuideActReplySummary(steps: 1, taken: 0, end: end, hasPicture: false, controls: 0).text
            == "steps 1, taken 0, ended \(word), picture no, controls 0")
    }
}

/// The app a model names in a run.
struct ScreenGuideAppChoiceTests {
    private func chosen(_ name: String, among apps: [ScreenGuideApp] = AppFixture.all) -> ScreenGuideApp? {
        ScreenGuideAppResolver.chosen(name: name, among: apps)
    }

    @Test(arguments: [("Safari", "safari"), ("微信", "wechat"), ("Systemeinstellungen", "settings"), ("Word", "word"), ("the Safari app", "safari"), ("Amazon Music", "amazon")])
    func theWholeNameInAnyLanguage(name: String, expected: String) { #expect(chosen(name)?.id == expected) }

    @Test(arguments: ["Photoshop", "Canary", "Safari and Mail", "Nothing", "", "app"])
    func noneOrSeveral(name: String) {
        #expect(chosen(name) == nil)
        #expect(chosen("Safari") != nil)
    }

    @Test func twoAppsWithOneNameAreNotChosenFrom() {
        let apps = [AppFixture.app("a", "Notes", pid: 5), AppFixture.app("b", "Notes")]
        #expect(chosen("Notes", among: apps) == nil)
        #expect(chosen("Notes", among: [apps[1]]) == apps[1])
    }

    @Test func ofTwoCopiesTheRunningOneIsTaken() {
        var copy = AppFixture.app("a", "Notes")
        copy.url = URL(fileURLWithPath: "/Elsewhere/Notes.app")
        let running = AppFixture.app("a", "Notes", pid: 5)
        #expect(chosen("Notes", among: [copy, running]) == running && chosen("Notes", among: [running, copy]) == running)
        var third = copy
        third.url = URL(fileURLWithPath: "/Third/Notes.app")
        #expect(chosen("Notes", among: [copy, third])?.id == "a")
    }
}

/// A message that is nothing but "stop" ends a run without a model.
struct ScreenGuideStopWordTests {
    /// cs de en es fil fr hr it ja ko nl pl pt-BR ru sk so tr uk zh-Hans zh-Hant.
    @Test(arguments: [
        "Zastav", "Stopp", "Halt!", "Anhalten", "Stop", "STOP!", "Please stop.", "Stop, please", "Detente", "Para", "Itigil", "Arrête", "Arrête s'il te plaît",
        "Zaustavi", "Fermati", "止めて", "ストップ", "멈춰", "정지", "Stop alsjeblieft", "Zatrzymaj", "Pare", "Стоп", "Остановись", "Zastav prosím", "Jooji", "Dur",
        "Зупинись", "停", "停！", "停止", "请停止", "停下", "停下來",
    ])
    func stops(text: String) { #expect(ScreenGuideInstantCommand.isStop(text)) }

    @Test(arguments: [
        "", " ", "!", "please", "stop the music", "Stop at 5", "Don't stop", "stop and open Notes", "stop\nMail", "stopwatch", "停止播放", "停止音乐",
        "不要停", "停车", "停一停再打开备忘录", "Stoppe die Musik", "nicht stoppen", "Stoppuhr", "arrête la musique", "para Juan", "para la música",
        "音楽を止めて", "止めないで", "음악 정지", "стоп-кадр", "останови музыку", "müziği durdur", "zatrzymaj muzykę",
    ])
    func isATask(text: String) {
        #expect(!ScreenGuideInstantCommand.isStop(text))
        // Not because nothing counts as stopping.
        #expect(ScreenGuideInstantCommand.isStop("stop"))
    }
}
