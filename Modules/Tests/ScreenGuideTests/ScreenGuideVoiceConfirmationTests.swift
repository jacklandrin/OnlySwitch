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

/// The talk key while a step waits for the user.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideVoiceConfirmationTests {
    private typealias Feature = ScreenGuideFeature
    private nonisolated static let step = ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: ActFixture.button("Everything"))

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
        await panel.until("the step") { panel.world.steps.value == [Self.step] }
        #expect(panel.state.act?.messages == ["Erase the cat"] && panel.state.act?.isHolding == false)
        #expect(panel.state.interjection == ScreenGuideInterjection())
        await panel.close()
    }

    @Test(arguments: ["用红色", "不要", "确认？"])
    func anythingElseIsAMessage(words: String) async {
        let panel = makePanel()
        await say(words, to: panel)
        await panel.until("the message") { panel.state.act?.messages == ["Erase the cat", words] }
        #expect(panel.world.steps.value.isEmpty)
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
        #expect(panel.world.steps.value == [Self.step])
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
