import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

/// Scrolling the front window by a page without a model.
@MainActor
struct ScreenGuideInstantScrollTests {
    private func text(_ outcome: ScreenGuideStepOutcome) -> String { ScreenGuideStrings.text(outcome.messageKey) }

    /// The run that was looked at is the one that acts and ends, and it ends last.
    private func expectOneRun(_ world: InstantWorld, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(Set(world.runs.value).count == 1, sourceLocation: sourceLocation)
        #expect(world.has("stop"), sourceLocation: sourceLocation)
        #expect(world.calls.value.last { ["observe", "stop"].contains($0) || $0.hasPrefix("perform ") } == "stop", sourceLocation: sourceLocation)
    }

    @Test(arguments: [("scroll down", false, "Feed"), ("请向上滚动。", true, "Text"), ("开始滚动", false, "Feed"), ("往下滚一下", false, "Feed")])
    func theLargestAreaThatCanDoItMovesByAPage(question: String, isUp: Bool, name: String) async throws {
        let world = InstantWorld(), panel = InstantPanel(world)
        // Scrolling has nothing to do with opening apps.
        world.allowsApps.setValue(false)
        await panel.submit(question)
        await panel.until("the result") { panel.state.phase == .instant(text(.scrolled)) }
        #expect(world.deeds == ["perform \(name)"] && world.count("observe") == 1)
        let step = try #require(world.steps.value.first)
        #expect(step.operation == .page(up: isUp))
        #expect(InstantWorld.page.elements.contains { $0.id == step.elementID && $0.facts == step.facts })
        #expect(panel.state.act == nil && panel.state.app == nil && !panel.state.isBusy)
        expectOneRun(world)
        panel.expectNoModel()
        await panel.close()
    }

    @Test func aWebPageCanMoveBothWaysAndIsNotToBeRevealed() {
        let page = ActFixture.button("") { $0.role = "AXScrollArea"; $0.actions = ["AXScrollToVisible"] }
        #expect(page.canPage(up: true) && page.canPage(up: false))
        let observation = ActFixture.observation([page])
        func decide(_ isUp: Bool?) -> ScreenGuideStepDecision {
            ScreenGuideActStepValidator.decide(
                .init(kind: .scroll(observation.elements[0].id, isUp: isUp), reason: ""), in: observation, generation: 1, targetPID: page.pid
            )
        }
        if case .fail = decide(nil) {} else { Issue.record("It is in view already") }
        if case let .automatic(step) = decide(false) { #expect(step.operation == .page(up: false)) } else { Issue.record("It can move") }
        let button = ActFixture.button("OK") { $0.actions = ["AXPress", "AXScrollToVisible"] }
        #expect(!button.canPage(up: false))
        // What says which way it goes is believed.
        let end = ActFixture.button("") { $0.role = "AXScrollArea"; $0.actions = ["AXScrollToVisible", "AXScrollUpByPage"] }
        #expect(end.canPage(up: true) && !end.canPage(up: false))
    }

    /// A list that fills most of a page is meant, a sidebar beside it is not.
    @Test(arguments: [(500.0, "List"), (150.0, "Page")]) func aListInAPageThatStandsStillIsMeant(width: Double, name: String) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.observation.setValue(.success(ActFixture.observation([
            InstantWorld.scrollArea("Page", CGRect(x: 0, y: 0, width: 800, height: 600)) { $0.actions = ["AXScrollToVisible"] },
            InstantWorld.scrollArea("List", CGRect(x: 0, y: 0, width: width, height: 600)),
        ])))
        await panel.submit("scroll down")
        await panel.until("the result") { panel.state.phase == .instant(text(.scrolled)) }
        #expect(world.deeds == ["perform \(name)"])
        await panel.close()
    }

    @Test func eachScrollIsARunOfItsOwn() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        for _ in 0..<2 {
            await panel.submit("scroll down")
            await panel.until("the result") { panel.state.phase == .instant(text(.scrolled)) }
            await panel.store.send(.askAgainTapped)
            await panel.settle()
            #expect(panel.state.phase == .asking)
        }
        #expect(Set(world.runs.value).count == 2 && world.deeds.count == 2)
        await panel.close()
    }

    /// The panel never takes the front from another app, so the user may have moved on.
    @Test func itIsTheWindowInFrontNow() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.front.setValue(InstantWorld.safari)
        await panel.submit("scroll down")
        await panel.until("the result") { panel.state.phase == .instant(text(.scrolled)) }
        #expect(!world.contexts.value.isEmpty && world.contexts.value.allSatisfy { $0 == InstantWorld.safari })
        await panel.close()
    }

    @Test func withoutAnythingToScrollTheModelIsAsked() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.observation.setValue(.success(ActFixture.observation([
            ActFixture.button("OK"), InstantWorld.scrollArea("List", ActFixture.frame) { $0.actions = ["AXScrollUpByPage"] },
        ])))
        await panel.submit("scroll down")
        await panel.expectAsked("scroll down")
        expectOneRun(world)
    }

    @Test func aWindowThatCannotBeReadIsAskedAbout() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.observation.setValue(.failure(.windowUnavailable))
        await panel.submit("scroll down")
        await panel.expectAsked("scroll down")
        expectOneRun(world)
    }

    private enum Missing: CaseIterable { case setting, accessibility, permittedApp, window }

    @Test(arguments: Missing.allCases)
    private func withoutPermissionNothingIsRead(missing: Missing) async {
        let world = InstantWorld()
        var context = ActFixture.context
        switch missing {
        case .setting: world.allowsAct.setValue(false)
        case .accessibility: world.hasAccessibility.setValue(false)
        case .permittedApp: world.isAvailable.setValue(false)
        case .window: context.windowID = nil
        }
        let panel = InstantPanel(world, context: context)
        await panel.submit("scroll down")
        await panel.expectAsked("scroll down")
        #expect(!world.has("observe"))
    }

    /// It may have scrolled, so the model must not scroll again. What is known is shown.
    @Test(arguments: [
        (ScreenGuideStepResult.performed(.unconfirmed), ScreenGuideStepOutcome.unconfirmed), (.unanswered(.unconfirmed), .unconfirmed),
        (.unanswered(.scrolled), .scrolled), (.performed(.failed), .failed), (.performed(.gone), .gone),
        (.performed(.windowChanged), .windowChanged),
    ])
    func anAttemptIsNeverFollowedByTheModel(result: ScreenGuideStepResult, outcome: ScreenGuideStepOutcome) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.result.setValue(result)
        await panel.submit("scroll down")
        await panel.until("the result") { panel.state.phase == .instant(text(outcome)) }
        await panel.settle()
        #expect(world.deeds.count == 1)
        expectOneRun(world)
        panel.expectNoModel()
        await panel.close()
    }

    @Test(arguments: [ScreenGuideStepResult.stale, .refused(.leftApp), .handOver(.deletes), .skipped])
    func whatWasNotAttemptedIsAsked(result: ScreenGuideStepResult) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.result.setValue(result)
        await panel.submit("scroll down")
        await panel.until("the model's answer") { panel.state.phase == .answered("From the model") }
        #expect(world.deeds.count == 1 && world.requests.value.first?.prompt.contains("Question: scroll down") == true)
        expectOneRun(world)
        await panel.close()
    }

    @Test func nothingScrollsAfterDismissal() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let gate = world.hold(.observe)
        await panel.submit("scroll down")
        await panel.until("the look") { world.has("observe") }
        await panel.store.send(.dismissTapped)
        gate.open()
        await panel.until("the end of the run") { world.has("stop") }
        await panel.settle()
        #expect(world.deeds.isEmpty && panel.state.context == nil && panel.state.phase == .asking)
        expectOneRun(world)
        panel.expectNoModel()
        await panel.close()
    }

    @Test func dismissalDuringTheScrollEndsTheRunAndShowsNothing() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let gate = world.hold(.perform)
        await panel.submit("scroll down")
        await panel.until("the scroll") { !world.deeds.isEmpty }
        await panel.store.send(.dismissTapped)
        gate.open()
        await panel.until("the end of the run") { world.has("stop") }
        await panel.settle()
        #expect(world.deeds.count == 1 && panel.state.context == nil && panel.state.phase == .asking)
        expectOneRun(world)
        panel.expectNoModel()
        await panel.close()
    }

    @Test func afterTheLockScreenTheModelIsNotAsked() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let gate = world.hold(.observe)
        world.observation.setValue(.failure(.blocked(.leftApp)))
        await panel.submit("scroll down")
        await panel.until("the look") { world.has("observe") }
        await panel.store.send(.voice(.interrupted))
        gate.open()
        await panel.until("the question field") { panel.state.phase == .asking }
        await panel.settle()
        #expect(world.deeds.isEmpty)
        expectOneRun(world)
        panel.expectNoModel()
        await panel.close()
    }

    /// Not only once the call has returned: nothing further may move for whoever finds the Mac.
    @Test func theLockScreenDuringTheScrollStopsTheRunAtOnce() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let gate = world.hold(.perform)
        await panel.submit("scroll down")
        await panel.until("the scroll") { !world.deeds.isEmpty }
        await panel.store.send(.voice(.interrupted))
        #expect(panel.state.phase == .asking && !panel.state.isBusy)
        await panel.until("the stop") { world.has("stop") }
        gate.open()
        await panel.settle()
        #expect(panel.state.phase == .asking && panel.state.context != nil && world.deeds.count == 1)
        expectOneRun(world)
        panel.expectNoModel()
        await panel.close()
    }

    @Test func aSlipOfTheTalkKeyKeepsTheResult() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        await panel.submit("scroll up")
        await panel.until("the result") { panel.state.phase == .instant(text(.scrolled)) }
        await panel.store.send(.voice(.pressed(ActFixture.context)))
        await panel.store.send(.voice(.released))
        await panel.settle()
        #expect(panel.state.phase == .instant(text(.scrolled)) && world.deeds.count == 1)
        await panel.close()
    }
}
