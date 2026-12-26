import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Which model a run asks, and that nothing goes anywhere the user has not agreed to.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActModelTests {
    private typealias World = ActWorld

    private func makeRun(_ choice: ScreenGuideModelChoice?, change: (ActWorld) -> Void = { _ in }) -> ActRun {
        let world = ActWorld()
        world.actModel.setValue(choice)
        change(world)
        return ActRun(world)
    }

    /// Runs one step, after which the window is read and the model asked again.
    private func passOneLook(_ run: ActRun) async {
        run.model.write(lines: World.press(World.one))
        run.model.finish()
        await run.pass(1, 0)
    }

    // MARK: A run

    @Test func withoutAChoiceTheSelectedModelIsUsed() async throws {
        let run = makeRun(nil)
        await run.start()
        let request = try #require(run.model.requests.value.first)
        #expect(request.model == ModelFixture.haiku && request.effort == .low)
        #expect(Set(run.world.checked.value) == ["claude"])
        await run.close()
    }

    @Test func theChosenModelIsAskedInEveryLook() async {
        let run = makeRun(ModelFixture.luna) {
            // Neither the selected model nor its consent matters to a run that does not use it.
            $0.refused.setValue(["claude"])
        }
        await run.start()
        await passOneLook(run)
        await run.asked(2)
        #expect(run.model.requests.value.map(\.model) == [ModelFixture.luna, ModelFixture.luna])
        #expect(run.model.requests.value.map(\.effort) == [.low, .low])
        #expect(Set(run.world.checked.value) == ["openai"])
        await run.close()
    }

    /// Consent was checked for this place, so the request may go to no other.
    @Test(arguments: [(ModelFixture.luna, "openai"), (nil, "claude")])
    func everyRequestOfARunNamesWhereItMayGo(choice: ScreenGuideModelChoice?, destinationID: String) async {
        let run = makeRun(choice)
        await run.start()
        await passOneLook(run)
        await run.asked(2)
        #expect(run.model.requests.value.map(\.destinationID) == [destinationID, destinationID])
        await run.close()
    }

    /// They are read for each look, so what the user changes meanwhile counts, and those kept here never go elsewhere.
    @Test func memoriesAreReadAgainForEachLook() async {
        let isOn = LockIsolated(true)
        let run = makeRun(ModelFixture.luna)
        run.store.dependencies.screenGuideMemory = ScreenGuideMemoryClient(isOn: { isOn.value }, load: {
            [ScreenGuideMemory(id: "a", text: "Use Sky"), ScreenGuideMemory(id: "b", text: "Lives in X", isLocalOnly: true)]
        })
        await run.start()
        #expect(run.sent(1).contains("Use Sky") && !run.sent(1).contains("Lives in X"))
        isOn.setValue(false)
        await passOneLook(run)
        await run.asked(2)
        #expect(!run.sent(2).contains("<memory>") && run.sent(2).contains("press"))
        await run.close()
    }

    @Test func consentForTheSelectedModelIsNotEnough() async {
        let run = makeRun(ModelFixture.luna) { $0.refused.setValue(["openai"]) }
        await run.store.send(.startTapped)
        await run.ended(.notAllowed)
        #expect(run.model.requests.value.isEmpty)
        await run.close()
    }

    /// It must not fall back to the selected model either.
    @Test func aProviderThatIsNotKnownEndsTheRun() async {
        let run = makeRun(ModelFixture.unknown)
        await run.store.send(.startTapped)
        await run.ended(.notAllowed)
        #expect(run.model.requests.value.isEmpty)
        await run.close()
    }

    @Test func consentWithdrawnWhileReadingTheWindowSendsNothing() async {
        let run = makeRun(ModelFixture.luna) { world in
            world.observation.setValue { [refused = world.refused] generation in
                refused.setValue(["openai"])
                return World.look(generation)
            }
        }
        await run.store.send(.startTapped)
        await run.ended(.notAllowed)
        #expect(run.world.looks == 1 && run.model.requests.value.isEmpty)
        await run.close()
    }

    /// The second request of a look is checked like the first.
    @Test func consentWithdrawnWhileTakingThePictureSendsNoPicture() async {
        let run = makeRun(ModelFixture.luna) { world in
            world.onPicture.setValue { [refused = world.refused] in refused.setValue(["openai"]) }
        }
        await run.start()
        run.model.write(lines: World.need)
        await run.ended(.notAllowed)
        #expect(run.world.calls.value.contains("picture") && run.model.requests.value.count == 1)
        await run.close()
    }

    @Test(arguments: [true, false])
    func anotherChoiceBetweenTwoLooksIsUsedOnlyWithConsent(hasConsent: Bool) async {
        let run = makeRun(ModelFixture.luna)
        await run.start()
        run.world.actModel.setValue(ModelFixture.gemini)
        if !hasConsent { run.world.refused.setValue(["gemini"]) }
        await passOneLook(run)
        if hasConsent {
            await run.asked(2)
            #expect(run.model.requests.value.map(\.model) == [ModelFixture.luna, ModelFixture.gemini])
        } else {
            await run.ended(.notAllowed)
            #expect(run.model.requests.value.count == 1)
        }
        await run.close()
    }

    @Test func clearingTheChoiceBetweenTwoLooksGoesBackToTheSelectedModel() async {
        let run = makeRun(ModelFixture.luna)
        await run.start()
        run.world.actModel.setValue(nil)
        await passOneLook(run)
        await run.asked(2)
        #expect(run.model.requests.value.map(\.model) == [ModelFixture.luna, ModelFixture.haiku])
        #expect(run.world.checked.value.last == "claude")
        await run.close()
    }

    /// The model whose consent was checked is the one that is asked, even if the setting changes at that moment.
    @Test func theCheckedModelIsTheOneThatIsAsked() async {
        let run = makeRun(ModelFixture.luna) { world in
            world.refused.setValue(["gemini"])
            world.onConsent.setValue { [actModel = world.actModel] in actModel.setValue(ModelFixture.gemini) }
        }
        await run.start()
        #expect(run.model.requests.value.map(\.model) == [ModelFixture.luna])
        await run.close()
    }

    // MARK: Consent before a question

    private func makePanel(_ choice: ScreenGuideModelChoice?, refused: Set<String>, allowsAct: Bool = true) -> InstantPanel {
        let world = InstantWorld()
        world.actModel.setValue(choice)
        world.refused.setValue(refused)
        world.allowsAct.setValue(allowsAct)
        world.speaks.setValue(false)
        return InstantPanel(world)
    }

    @Test func consentIsAskedOnceForTheOtherDestination() async {
        let panel = makePanel(ModelFixture.luna, refused: ["openai"])
        await panel.store.send(.invoked(ActFixture.context))
        #expect(panel.state.phase == .needsConsent(.init(id: "openai", displayName: "Openai")))
        await panel.store.send(.consentAccepted)
        #expect(panel.state.phase == .asking && panel.world.recorded.value == ["openai"])
        await panel.store.send(.invoked(ActFixture.context))
        #expect(panel.state.phase == .asking)
        // Another model at the same destination needs no new one.
        panel.world.actModel.setValue(ModelFixture.sol)
        await panel.store.send(.invoked(ActFixture.context))
        #expect(panel.state.phase == .asking)
        await panel.close()
    }

    /// Agreeing to one is not agreeing to both.
    @Test func eachDestinationIsNamedAndAgreedToAlone() async {
        let panel = makePanel(ModelFixture.luna, refused: ["claude", "openai"])
        await panel.store.send(.invoked(ActFixture.context))
        #expect(panel.state.phase == .needsConsent(InstantWorld.model))
        await panel.store.send(.consentAccepted)
        #expect(panel.state.phase == .needsConsent(.init(id: "openai", displayName: "Openai")))
        #expect(panel.world.recorded.value == ["claude"])
        await panel.store.send(.consentAccepted)
        #expect(panel.state.phase == .asking && panel.world.recorded.value == ["claude", "openai"])
        await panel.close()
    }

    @Test(arguments: [
        (ModelFixture.luna, false), (ModelFixture.haiku, true), (ModelFixture.unknown, true), (nil, true),
    ] as [(ScreenGuideModelChoice?, Bool)])
    func otherwiseThereIsNothingToAgreeTo(choice: ScreenGuideModelChoice?, allowsAct: Bool) async {
        let panel = makePanel(choice, refused: ["openai"], allowsAct: allowsAct)
        await panel.store.send(.invoked(ActFixture.context))
        #expect(panel.state.phase == .asking)
        await panel.submit("What is this?")
        await panel.expectAsked("What is this?")
    }

    /// Without Accessibility there are no runs, so the other model is never asked.
    @Test func withoutAccessibilityTheOtherModelNeedsNoConsent() async {
        let panel = makePanel(ModelFixture.luna, refused: ["openai"])
        panel.world.hasAccessibility.setValue(false)
        await panel.store.send(.invoked(ActFixture.context))
        #expect(panel.state.phase == .asking)
        await panel.close()
    }

    @Test func aChoiceMadeWhileThePanelIsOpenAsksBeforeTheQuestionIsSent() async {
        let panel = makePanel(nil, refused: ["openai"])
        await panel.store.send(.invoked(ActFixture.context))
        #expect(panel.state.phase == .asking)
        panel.world.actModel.setValue(ModelFixture.luna)
        await panel.submit("What is this?")
        #expect(panel.state.phase == .needsConsent(.init(id: "openai", displayName: "Openai")))
        await panel.settle()
        panel.expectNoModel()
        await panel.close()
    }

    // MARK: Questions, offers and lessons

    @Test func aQuestionIsForTheSelectedModelEvenIfItLeadsToAnOffer() async throws {
        let panel = makePanel(ModelFixture.luna, refused: [])
        panel.world.reply.setValue(#"{"answer":"I can do that.","act":true}"#)
        await panel.submit("Make a note")
        await panel.until("the offer") { panel.state.act != nil }
        let request = try #require(panel.world.requests.value.first)
        #expect(request.model == nil && request.effort == nil)
        #expect(request.systemInstructions.contains(#""act": true"#))
        #expect(panel.state.turns.map(\.destinationID) == ["claude"])
        await panel.close()
    }

    /// The question itself does not need the other model, so it is still answered.
    @Test func noOfferIsMadeWithoutConsentForTheModelOfARun() async throws {
        let panel = makePanel(ModelFixture.luna, refused: [])
        panel.world.reply.setValue(#"{"answer":"I can do that.","act":true}"#)
        let gate = panel.world.hold(.capture)
        await panel.submit("Make a note")
        await panel.until("the capture") { panel.world.has("capture") }
        panel.world.refused.setValue(["openai"])
        gate.open()
        await panel.until("the answer") { panel.state.phase == .answered("I can do that.") }
        #expect(panel.state.act == nil)
        let request = try #require(panel.world.requests.value.first)
        #expect(!request.systemInstructions.contains(#""act": true"#))
        await panel.close()
    }

    @Test func noOfferIsMadeForAProviderThatIsNotKnown() async {
        let panel = makePanel(ModelFixture.unknown, refused: [])
        panel.world.reply.setValue(#"{"answer":"I can do that.","act":true}"#)
        await panel.submit("Make a note")
        await panel.until("the answer") { panel.state.phase == .answered("I can do that.") }
        #expect(panel.state.act == nil)
        await panel.close()
    }

    @Test func aLessonIsForTheSelectedModel() async {
        let requests = LockIsolated<[ScreenGuideModelRequest]>([])
        var teach = ScreenGuideTeachClient()
        teach.surroundings = { TeachFixture.surroundings() }
        teach.scene = { _ in TeachFixture.scene }
        var screen = ScreenGuideScreenClient()
        screen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: ActFixture.frame) }
        var model = ScreenGuideModelClient()
        model.destination = { InstantWorld.model }
        model.destinationOf = ModelFixture.destination
        model.ask = { request in
            requests.withValue { $0.append(request) }
            throw ScreenGuideFailure.requestFailed
        }
        var preferences = ScreenGuidePreferencesClient()
        preferences.hasConsent = { $0 == "claude" }
        preferences.allowsAct = { true }
        preferences.actModel = { ModelFixture.luna }
        let looker = ScreenGuideTeachLooker(teach: teach, screen: screen, model: model, preferences: preferences)
        #expect(await looker.look(goal: "Make a note", steps: [], destinationID: "claude") == .pause(.failed(.requestFailed)))
        #expect(requests.value.count == 1 && requests.value.allSatisfy { $0.model == nil && $0.effort == nil })
    }
}
