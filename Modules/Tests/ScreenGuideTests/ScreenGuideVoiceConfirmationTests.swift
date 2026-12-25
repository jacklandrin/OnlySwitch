import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

struct ScreenGuideConfirmWordsTests {
    private typealias Command = ScreenGuideInstantCommand

    @Test func everyLanguageHasWordsAndNoneStops() {
        #expect(ScreenGuideConfirmWords.all.count == 20 && Set(ScreenGuideConfirmWords.all.map(\.language)).count == 20)
        for words in ScreenGuideConfirmWords.all {
            #expect(!words.yes.isEmpty && !words.goOn.isEmpty && !words.done.isEmpty)
            for word in words.yes + words.goOn {
                #expect(Command.isConfirmation(word, in: words.language) && !Command.isStop(word), "\(word)")
            }
            for word in words.done { #expect(Command.isConfirmation(word, in: words.language, isDone: true) && !Command.isStop(word), "\(word)") }
        }
    }

    @Test(arguments: [
        ("确认", "zh-CN"), ("确认。", "zh-Hans-CN"), (" 好的，确认！", "zh-CN"), ("请确认", "zh-CN"), ("確認", "zh-TW"), ("確認", "yue-HK"), ("Yes, confirm.", "en-GB"),
        ("OK please", "en-US"), ("Ja, bitte", "de-DE"), ("はい、確認します。", "ja-JP"), ("Sí, confirmar", "es-MX"), ("Confirm", "zh-CN"), ("ano", "cs-CZ"), ("Sim", "pt-PT"),
    ])
    func aYesInItsUsualForms(said: String, locale: String) { #expect(Command.isConfirmation(said, in: locale)) }

    /// The same sounds mean something else elsewhere.
    @Test(arguments: [("ano", "fil-PH"), ("Так", "ru-RU"), ("tak", "cs-CZ"), ("ja", "pl-PL"), ("确认", "en-US"), ("いいです", "ja-JP"), ("可以了", "zh-CN"), ("Yes", "")])
    func aWordOfAnotherLanguageOrARefusalIsNone(said: String, locale: String) {
        #expect(Command.isConfirmation(said, in: locale) == (said == "Yes"))
    }

    @Test(arguments: [
        "", "。", "不确认", "不要", "不可以", "取消", "别", "停", "确认？", "可以吗", "好像不对", "确认之前先换个颜色", "可以，但是用红色", "好，等一下", "No", "Don't confirm",
        "yes but blue", "ok, stop", "not ok", "Confirm?", "nein", "non", "いいえ", "아니요", "нет", "好了", "Done", "Yes yes yes yes",
    ])
    func anythingElseIsNone(said: String) {
        for words in ScreenGuideConfirmWords.all { #expect(!Command.isConfirmation(said, in: words.language), "\(words.language)") }
    }
}

struct ScreenGuideSpokenReplyTests {
    private func judge(_ words: String, _ locale: String = "zh-CN", isDone: Bool = false, allowsMishearing: Bool = true) -> ScreenGuideSpokenReply {
        .judge(words, in: locale, isDone: isDone, allowsMishearing: allowsMishearing)
    }

    /// The same sound in other characters counts, but not for what is serious.
    @Test(arguments: ["确人", "却认。", "缺人", "我却认", "雀定", "却仍"])
    func aMisheardYes(said: String) {
        #expect(judge(said) == .yes && judge(said, allowsMishearing: false) == .unclear)
        #expect(judge(said + "？") == .unclear)
        #expect(judge(said, "yue-HK") != .yes && judge(said, "ja-JP") != .yes && judge(said, "en-US") != .yes)
    }

    @Test(arguments: [
        ("确认？", "zh-CN"), ("嗯", "zh-CN"), ("。", "zh-CN"), ("请", "zh-CN"), ("Conform", "en-US"), ("Uh", "en-US"), ("bestätigten", "de-DE"),
        ("подтверждая", "ru-RU"), ("号", "zh-CN"), ("うん", "ja-JP"),
    ])
    func whatIsUnclearIsSaidAgain(said: String, locale: String) { #expect(judge(said, locale) == .unclear) }

    @Test(arguments: [
        ("不", "zh-CN"), ("不要", "zh-CN"), ("不行", "zh-CN"), ("不确认", "zh-CN"), ("别确认", "zh-CN"), ("不同意", "zh-CN"), ("取消", "zh-CN"), ("停", "zh-CN"),
        ("用红色", "zh-CN"), ("红色", "zh-CN"), ("灰的", "zh-CN"), ("画小狗", "zh-CN"), ("画狗", "zh-CN"), ("换铅笔", "zh-CN"), ("确认之前先换个颜色", "zh-CN"),
        ("No", "en-US"), ("Stop", "en-US"), ("Red", "en-US"), ("Use blue", "en-US"), ("Don't confirm", "en-US"), ("nesouhlasím", "cs-CZ"),
        ("nepotvrdzujem", "sk-SK"), ("nicht bestätigen", "de-DE"), ("错", "zh-CN"), ("红", "zh-CN"), ("等一下", "zh-CN"), ("up", "en-US"), ("確認しません", "ja-JP"), ("確認するな", "ja-JP"),
        ("お願いしません", "ja-JP"), ("확인 안 해", "ko-KR"), ("계속 안 해", "ko-KR"), ("onaylamıyorum", "tr-TR"), ("onaylama", "tr-TR"),
        ("desacuerdo", "es-ES"), ("disaccordo", "it-IT"), ("いいえ", "ja-JP"), ("아니요", "ko-KR"), ("нет", "ru-RU"),
    ])
    func refusalsAndRequestsAreMessages(said: String, locale: String) {
        for allowsMishearing in [true, false] { #expect(judge(said, locale, allowsMishearing: allowsMishearing) == .message) }
    }

    /// What the log says has none of the user's or the model's words.
    @Test func theLogHasFixedWords() {
        let step = ScreenGuideStep(generation: 1, elementID: 1, operation: .replaceText("secret"), facts: ActFixture.button("Everything"))
        #expect(ScreenGuideActLog.text(.confirming(step, [.deletes, .mayRepeat])) == "confirm replace text, warnings deletes+mayRepeat")
        #expect(ScreenGuideActLog.text(.confirming(step, [])) == "confirm replace text, warnings none")
        #expect(ScreenGuideActLog.text(.handingOver(step, .deletes)) == "user does replace text, because deletes")
        #expect(ScreenGuideActLog.text(.looking) == nil)
        #expect(ScreenGuideActEnd.done("secret").logName == "done" && ScreenGuideActEnd.cannot("secret").logName == "cannot")
        #expect(ScreenGuideActEnd.blocked(.password).logName == "blocked(password)" && ScreenGuideActEnd.model(.timedOut).logName == "model(timedOut)")
    }
}

/// The talk key while a step waits for the user.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideVoiceConfirmationTests {
    private typealias Feature = ScreenGuideFeature
    private nonisolated static let step = ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: ActFixture.button("Everything"))

    /// The engine is told what the user knew.
    private nonisolated static var confirmed: ScreenGuideStep {
        var step = step
        step.confirmed = [.deletes]
        return step
    }

    private func makePanel(_ stage: ScreenGuideActFeature.Stage = .confirming(step, [.deletes]), isArmed: Bool = true) -> InstantPanel {
        let world = InstantWorld()
        world.readiness.setValue(.ready(ScreenGuideSpeechLocale(identifier: "zh-CN", engine: .speech)))
        world.speaks.setValue(false)
        return InstantPanel(world) { state in
            var act = ScreenGuideActFeature.State(context: ActFixture.context, goal: "Erase the cat")
            act.run = UUID(0)
            act.stage = stage
            act.generation = 1
            act.isArmed = isArmed
            act.last = .init(observation: InstantWorld.page, unchanged: 0)
            state.act = act
            state.interjection = ScreenGuideInterjection()
        }
    }

    private func say(_ words: String, to panel: InstantPanel, whileSpeaking: () async -> Void = {}) async {
        await panel.store.send(.voice(.pressed(InstantWorld.safari)))
        panel.world.speech.continuation.yield(.started)
        await panel.settle()
        await panel.world.clock.advance(by: Feature.minimumHold)
        await panel.settle()
        await whileSpeaking()
        await panel.store.send(.voice(.released))
        await panel.settle()
        panel.world.speech.continuation.yield(.finished(words))
        await panel.settle()
    }

    @Test func aYesConfirmsTheStepOnce() async {
        let panel = makePanel()
        await say("确认。", to: panel)
        await panel.until("the step") { panel.world.steps.value == [Self.confirmed] }
        #expect(panel.state.act?.messages == ["Erase the cat"] && panel.state.act?.isHolding == false)
        #expect(panel.state.interjection == ScreenGuideInterjection())
        await panel.close()
    }

    @Test(arguments: ["用红色", "不要", "不确认", "先画小狗"])
    func anythingElseIsAMessage(words: String) async {
        let panel = makePanel()
        await say(words, to: panel)
        await panel.until("the message") { panel.state.act?.messages == ["Erase the cat", words] }
        #expect(panel.world.steps.value.isEmpty)
        await panel.close()
    }

    /// The step stays, nothing is done, and the next yes is for it.
    @Test func whatIsUnclearIsShownAndSaidAgain() async {
        let panel = makePanel()
        await say("确人", to: panel)
        #expect(panel.state.interjection?.heard?.words == "确人" && panel.state.interjection?.text == "")
        #expect(panel.state.act?.messages == ["Erase the cat"] && panel.world.steps.value.isEmpty)
        #expect(panel.state.act?.isWaiting == true && panel.state.act?.isHolding == false)
        await panel.world.clock.advance(by: Feature.armDelay)
        await panel.settle()
        #expect(panel.state.act?.isArmed == true)
        await panel.store.send(.voice(.pressed(InstantWorld.safari)))
        #expect(panel.state.interjection?.heard == nil && panel.state.interjection?.waiting?.wasArmed == true)
        await panel.close()
    }

    @Test func aMisheardYesConfirmsWhatIsHarmless() async {
        let panel = makePanel(.confirming(Self.step, []))
        await say("确人", to: panel)
        await panel.until("the step") { panel.world.steps.value == [Self.step] }
        #expect(panel.state.act?.messages == ["Erase the cat"])
        await panel.close()
    }

    /// No warning says so, but something may be lost all the same.
    @Test(arguments: [
        (ScreenGuideActFeature.Stage.confirming(step, []), ScreenGuideSpokenReply.yes), (.confirming(step, [.defaultButton]), .yes),
        (.confirming(step, [.deletes]), .unclear), (.confirming(step, [.sends]), .unclear), (.confirming(step, [.changesWallpaper]), .unclear), (.confirming(Self.other(.replaceText("")), []), .unclear), (.handingOver(step, .deletes), .unclear),
        (.confirming(Self.other(.click(ScreenGuidePoint(x: 1, y: 1), count: 1)), [.unnamedPoint]), .unclear), (.confirming(Self.other(.draw([])), []), .unclear),
    ])
    func aMisheardYesIsNotEnoughWhereSomethingMayBeLost(stage: ScreenGuideActFeature.Stage, reply: ScreenGuideSpokenReply) {
        var act = ScreenGuideActFeature.State(context: ActFixture.context, goal: "Draw a cat")
        act.stage = stage
        #expect(act.reply("确人", in: "zh-CN") == reply && act.reply("确认", in: "zh-CN") == .yes)
    }

    private nonisolated static func other(_ operation: ScreenGuideOperation) -> ScreenGuideStep {
        ScreenGuideStep(generation: 1, elementID: 1, operation: operation, facts: ActFixture.button("Everything"))
    }

    @Test(arguments: [ScreenGuideActFeature.Action.expired(step.id), .targetMoved(step.id), .stopTapped])
    func whatWasHeardEndsWithTheStep(action: ScreenGuideActFeature.Action) async {
        let panel = makePanel()
        await say("嗯", to: panel)
        #expect(panel.state.interjection?.heard != nil)
        await panel.store.send(.act(action))
        await panel.settle()
        #expect(panel.state.interjection?.heard == nil && panel.state.question != "嗯")
        await panel.close()
    }

    @Test func whatWasHeardGoesWithTheStep() async {
        let panel = makePanel()
        await say("嗯", to: panel)
        #expect(panel.state.interjection?.heard != nil)
        await panel.store.send(.act(.heard("Use red")))
        await panel.settle()
        #expect(panel.state.interjection?.heard == nil && panel.state.interjection != nil)
        await panel.close()
    }

    /// No step was shown when the key went down, so the yes was meant for something else.
    @Test func aYesToNothingIsAMessage() async {
        let panel = makePanel(.looking)
        await say("Yes", to: panel)
        await panel.until("the message") { panel.state.act?.messages == ["Erase the cat", "Yes"] }
        #expect(panel.world.steps.value.isEmpty)
        await panel.close()
    }

    @Test func aYesToAnotherStepDoesNothing() async {
        let panel = makePanel()
        await panel.store.send(.act(.holding(true)))
        await panel.store.send(.act(.agreed(ScreenGuideStep.ID(0, 0))))
        await panel.settle()
        #expect(panel.world.steps.value.isEmpty && panel.state.act?.isHolding == false && panel.state.act?.isWaiting == true)
        await panel.close()
    }

    /// The words were meant for what was shown before.
    @Test func aYesToAStepThatHasJustAppearedOnlyGoesOn() async {
        let panel = makePanel(isArmed: false)
        await say("确认", to: panel)
        #expect(panel.world.steps.value.isEmpty && panel.state.act?.isWaiting == true && panel.state.act?.isHolding == false)
        #expect(panel.state.act?.messages == ["Erase the cat"])
        await panel.close()
    }

    /// The key-up was lost, and somebody said it later.
    @Test func aYesAfterTheLongestRecordingDoesNotConfirm() async {
        let panel = makePanel()
        await panel.store.send(.voice(.pressed(InstantWorld.safari)))
        panel.world.speech.continuation.yield(.started)
        await panel.settle()
        await panel.world.clock.advance(by: Feature.minimumHold)
        await panel.settle()
        await panel.store.send(.voice(.maximumReached))
        panel.world.speech.continuation.yield(.finished("OK"))
        await panel.until("the message") { panel.state.act?.messages == ["Erase the cat", "OK"] }
        #expect(panel.world.steps.value.isEmpty)
        await panel.close()
    }

    @Test(arguments: [true, false])
    func stopWhileAYesIsSaidDropsIt(isStillSpeaking: Bool) async {
        let panel = makePanel()
        await panel.store.send(.voice(.pressed(InstantWorld.safari)))
        panel.world.speech.continuation.yield(.started)
        await panel.settle()
        await panel.world.clock.advance(by: Feature.minimumHold)
        await panel.settle()
        if !isStillSpeaking { await panel.store.send(.voice(.released)) }
        await panel.settle()
        await panel.store.send(.act(.stopTapped))
        if isStillSpeaking { await panel.store.send(.voice(.released)) }
        panel.world.speech.continuation.yield(.finished("确认"))
        await panel.settle()
        #expect(panel.state.act?.stage == .finished(.stopped) && panel.state.interjection == nil && !panel.state.isTalkKeyDown)
        #expect(panel.world.steps.value.isEmpty && panel.world.requests.value.isEmpty)
        await panel.close()
    }

    @Test(arguments: [true, false])
    func aClickAndAYesTogetherActOnce(isClickFirst: Bool) async {
        let panel = makePanel()
        for isClick in [isClickFirst, !isClickFirst] {
            await panel.store.send(.act(isClick ? .confirmTapped(Self.step.id) : .agreed(Self.step.id)))
        }
        await panel.until("the step") { !panel.world.steps.value.isEmpty }
        await panel.settle()
        #expect(panel.world.steps.value == [Self.confirmed])
        await panel.close()
    }

    @Test func typingItDoesNotConfirm() async {
        let panel = makePanel()
        await panel.store.send(.interjection(.typing(true)))
        await panel.store.send(.interjection(.textChanged("Yes")))
        await panel.store.send(.interjection(.sendTapped))
        await panel.until("the message") { panel.state.act?.messages == ["Erase the cat", "Yes"] }
        #expect(panel.world.steps.value.isEmpty)
        await panel.close()
    }

    @Test func whenActWasTurnedOffNothingIsDone() async {
        let panel = makePanel()
        await say("Yes", to: panel) { panel.world.allowsAct.setValue(false) }
        await panel.until("the end") { panel.state.act?.stage == .finished(.notAllowed) }
        #expect(panel.world.steps.value.isEmpty)
        await panel.close()
    }

    @Test func afterAStepOfTheirOwnTheUserSaysSo() async {
        let panel = makePanel(.handingOver(Self.step, .deletes))
        await say("好了", to: panel)
        await panel.until("the next look") { panel.world.has("observe") }
        #expect(panel.state.act?.records.map(\.outcome) == [.leftToUser] && panel.world.steps.value.isEmpty)
        #expect(panel.state.act?.messages == ["Erase the cat"])
        await panel.close()
    }
}
