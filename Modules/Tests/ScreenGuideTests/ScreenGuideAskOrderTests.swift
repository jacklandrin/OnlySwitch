import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// What happens side by side before a question is sent, and what never does.
@MainActor
struct ScreenGuideAskOrderTests {
    private typealias Part = InstantWorld.Part
    /// Read beside the capture.
    private nonisolated static let beside: [InstantWorld.Part] = [.switches, .act]

    @Test func theOthersBeginWhileTheCaptureIsUnderWay() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let gate = world.hold(.capture)
        await panel.submit("What is this?")
        await panel.until("all of them") { world.has("capture") && Self.beside.allSatisfy { world.has($0.rawValue) } }
        await panel.settle()
        #expect(world.requests.value.isEmpty && panel.state.phase == .thinking)
        gate.open()
        await panel.expectAsked("What is this?")
    }

    /// And the other way round: none of them holds up the capture or another one.
    @Test(arguments: beside)
    func noneWaitsForAnother(slow: InstantWorld.Part) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let gate = world.hold(slow)
        await panel.submit("What is this?")
        await panel.until("all of them") { ([.capture] + Self.beside).allSatisfy { world.has($0.rawValue) } }
        await panel.settle()
        #expect(world.requests.value.isEmpty && panel.state.phase == .thinking)
        gate.open()
        await panel.expectAsked("What is this?")
    }

    /// Otherwise a window that moves during the capture would go unnoticed.
    @Test func theFrameIsReadBeforeTheCapture() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let gate = world.hold(.window)
        await panel.submit("What is this?")
        await panel.until("the frame") { world.has("window") }
        await panel.settle()
        #expect(!world.has("capture"))
        gate.open()
        await panel.expectAsked("What is this?")
    }

    /// What is captured, and whether a run is possible, depends on what is in front.
    @Test func theContextComesFirst() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.front.setValue(InstantWorld.safari)
        let gate = world.hold(.front)
        await panel.submit("What is this?")
        await panel.until("the context") { world.has("front") }
        await panel.settle()
        #expect(world.calls.value == ["front"])
        gate.open()
        await panel.until("the model's answer") { panel.state.phase == .answered("From the model") }
        #expect(world.contexts.value == [InstantWorld.safari] && panel.state.context == InstantWorld.safari)
        #expect(world.requests.value.first?.prompt.contains("Safari") == true)
        await panel.close()
    }

    /// The one that is held up is the last to end, so the check must come after all of them.
    @Test(arguments: [InstantWorld.Part.front, .capture, .window, .switches, .act])
    func consentWithdrawnMeanwhileSendsNothing(slow: InstantWorld.Part) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let gate = world.hold(slow)
        await panel.submit("What is this?")
        await panel.until("\(slow)") { world.has(slow.rawValue) }
        await panel.settle()
        world.hasConsent.setValue(false)
        gate.open()
        await panel.until("the consent") { panel.state.phase == .needsConsent(InstantWorld.model) }
        await panel.settle()
        #expect(world.requests.value.isEmpty && panel.state.turns.isEmpty)
        await panel.close()
    }

    @Test(arguments: [InstantWorld.Part.capture, .window, .switches, .act])
    func dismissalMeanwhileSendsNothing(slow: InstantWorld.Part) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let gate = world.hold(slow)
        await panel.submit("What is this?")
        await panel.until("\(slow)") { world.has(slow.rawValue) }
        await panel.store.send(.dismissTapped)
        gate.open()
        await panel.settle()
        #expect(world.requests.value.isEmpty && panel.state.context == nil && panel.state.phase == .asking)
        await panel.close()
    }

    /// Running side by side must not read what is turned off.
    @Test func whatIsTurnedOffIsNotRead() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.allowsSwitches.setValue(false)
        world.allowsAct.setValue(false)
        await panel.submit("What is this?")
        await panel.expectAsked("What is this?")
        #expect(!world.has("switches") && !world.has("act") && !world.has("apps"))
    }
}
