import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

@MainActor
struct ScreenGuideTeachFeatureTests {
    private typealias Feature = ScreenGuideTeachFeature

    /// Plays the screen and the model, and records what is taken and sent.
    private final class World: Sendable {
        let surroundings = LockIsolated(TeachFixture.surroundings())
        let scene = LockIsolated(TeachFixture.scene)
        let replies: LockIsolated<[String]>
        let captures = LockIsolated<[ScreenGuideContext]>([])
        let prompts = LockIsolated<[String]>([])
        let spoken = LockIsolated<[String]>([])
        let onCapture = LockIsolated<@Sendable () -> Void>({})
        /// The stream of the watch that is under way.
        let watch = LockIsolated<AsyncStream<ScreenGuideTeachSnapshot>.Continuation?>(nil)
        let watches = LockIsolated(0)

        init(_ replies: [String]) { self.replies = LockIsolated(replies) }

        /// Waits for the watch, then shows the same thing until it counts as quiet.
        func show(_ snapshot: ScreenGuideTeachSnapshot, times: Int = 1, watch number: Int) async {
            while watches.value < number { await Task.yield() }
            for _ in 0..<times { watch.value?.yield(snapshot) }
        }
    }

    private static func step(_ text: String) -> String { #"{"step":"\#(text)","target":{"label":"New"}}"# }

    private func makeStore(
        _ world: World, clock: TestClock<Duration> = TestClock(), _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<Feature> {
        var state = Feature.State(goal: "How do I make a note?")
        state.isArmed = true
        let store = TestStore(initialState: state) { Feature() } withDependencies: {
            $0.continuousClock = clock
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideModel.ask = { request in
                world.prompts.withValue { $0.append(request.prompt) }
                return world.replies.withValue { $0.count > 1 ? $0.removeFirst() : $0[0] }
            }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuideScreen.capture = { context, scope in
                #expect(scope == .window)
                world.captures.withValue { $0.append(context) }
                world.onCapture.value()
                return ScreenGuideCapture(jpeg: Data([1]), frame: ActFixture.frame)
            }
            $0.screenGuideTeach.surroundings = { world.surroundings.value }
            $0.screenGuideTeach.scene = { _ in world.scene.value }
            $0.screenGuideTeach.aim = { _, _, _ in TeachFixture.step().aim }
            $0.screenGuideTeach.watch = {
                let (stream, continuation) = AsyncStream.makeStream(of: ScreenGuideTeachSnapshot.self)
                world.watch.setValue(continuation)
                world.watches.withValue { $0 += 1 }
                return stream
            }
            configure(&$0)
        }
        store.exhaustivity = .off
        return store
    }

    private func start(_ store: TestStoreOf<Feature>) async {
        await store.send(.startTapped)
        await store.receive(\.looked)
    }

    @Test func aLessonLooksOnlyWhenSomethingHappened() async {
        let world = World([Self.step("Click New"), Self.step("Click Save"), #"{"done":"Ready"}"#])
        let store = makeStore(world)
        await start(store)
        #expect(store.state.stage == .showing(TeachFixture.step()) && store.state.highlight == TeachFixture.highlight)
        await world.show(TeachFixture.snapshot(), times: 20, watch: 1)
        await Task.megaYield()
        #expect(world.captures.value.count == 1)
        world.scene.withValue { $0.windows = [7, 8] }
        await world.show(TeachFixture.snapshot(windows: [7, 8]), times: 4, watch: 1)
        await store.receive(\.changed)
        #expect(store.state.stage == .looking && store.state.highlight == nil)
        await store.receive(\.looked)
        #expect(store.state.steps == ["Click New", "Click Save"] && world.captures.value.count == 2)
        #expect(world.prompts.value[1].contains(#"1. {"step":"Click New"}"#))
        await store.send(.nextTapped(store.state.generation))
        await store.receive(\.looked)
        #expect(store.state.stage == .finished(.done("Ready")))
        await store.finish()
    }

    @Test func startNeedsAnArmedButton() async {
        let store = makeStore(World([Self.step("A")]))
        store.exhaustivity = .on
        await store.send(.nextTapped(0))
        await store.send(.stopTapped)
        await store.send(.timeIsUp)
    }

    @Test func whatBelongsToAnEarlierStepTakesNoPicture() async {
        let world = World([Self.step("Click New"), Self.step("Click Save")])
        let store = makeStore(world)
        await start(store)
        await store.send(.nextTapped(1))
        await store.receive(\.looked)
        await store.send(.nextTapped(1))
        await store.send(.changed(1))
        await store.send(.expired(1))
        #expect(store.state.stage == .showing(TeachFixture.step("Click Save")) && world.captures.value.count == 2)
        await store.send(.stopTapped)
    }

    @Test func followsTheUserToAnotherApp() async {
        let world = World([Self.step("Open System Settings"), Self.step("Click General")])
        let store = makeStore(world)
        await start(store)
        let settings = TeachFixture.surroundings(pid: 77, app: "System Settings", window: 9, bundle: "com.apple.systempreferences")
        world.surroundings.setValue(settings)
        await world.show(TeachFixture.snapshot(settings, windows: [9]), times: 3, watch: 1)
        await store.receive(\.changed)
        await store.receive(\.looked)
        #expect(store.state.step?.appName == "System Settings" && world.captures.value.map(\.pid) == [42, 77])
        await store.send(.stopTapped)
    }

    @Test func nothingIsCapturedWhileAPasswordIsTyped() async {
        let world = World([Self.step("Enter your password"), Self.step("Click Save")])
        let store = makeStore(world)
        await start(store)
        let secret = TeachFixture.surroundings(secret: true)
        world.surroundings.setValue(secret)
        await world.show(TeachFixture.snapshot(secret), watch: 1)
        await store.receive(\.pauseNeeded)
        #expect(store.state.stage == .paused(.secret) && store.state.step?.instruction == "Enter your password")
        await store.send(.nextTapped(1))
        await store.receive(\.looked)
        #expect(store.state.stage == .paused(.secret) && world.captures.value.count == 1)
        world.surroundings.setValue(TeachFixture.surroundings())
        // Only the user goes on.
        await Task.megaYield()
        #expect(world.captures.value.count == 1 && world.watches.value == 1)
        await store.send(.nextTapped(2))
        await store.receive(\.looked)
        #expect(store.state.step?.instruction == "Click Save")
        await store.send(.stopTapped)
    }

    @Test func aPictureTakenAsAPasswordFieldAppearedIsNotSent() async {
        let world = World([Self.step("A")])
        world.onCapture.setValue { world.surroundings.setValue(TeachFixture.surroundings(secret: true)) }
        let store = makeStore(world)
        await start(store)
        #expect(store.state.stage == .paused(.secret) && world.captures.value.count == 1 && world.prompts.value.isEmpty)
        await store.send(.stopTapped)
    }

    @Test func withoutAWindowItWaitsForOne() async {
        let world = World([Self.step("Click General")])
        world.surroundings.setValue(TeachFixture.surroundings(app: "Finder", window: nil))
        let store = makeStore(world)
        await start(store)
        #expect(store.state.stage == .paused(.noWindow))
        world.surroundings.setValue(TeachFixture.surroundings())
        await world.show(TeachFixture.snapshot(), times: 3, watch: 1)
        await store.receive(\.changed)
        await store.receive(\.looked)
        #expect(store.state.step?.instruction == "Click General")
        await store.send(.stopTapped)
    }

    @Test func theSameStepForTheSameScreenEndsTheLesson() async {
        let store = makeStore(World([Self.step("Click New")]))
        await start(store)
        await store.send(.nextTapped(1))
        await store.receive(\.looked)
        #expect(store.state.repeats == 2 && store.state.steps == ["Click New"])
        await store.send(.nextTapped(2))
        await store.receive(\.looked)
        #expect(store.state.stage == .finished(.noProgress))
        await store.finish()
    }

    @Test func stepsAndLooksAreLimited() async {
        let store = makeStore(World((1...30).map { Self.step("Step \($0)") }))
        await start(store)
        while store.state.isRunning, store.state.generation < 40 {
            await store.send(.nextTapped(store.state.generation))
            await store.skipReceivedActions(strict: false)
            await Task.megaYield()
            await store.skipReceivedActions(strict: false)
        }
        #expect(store.state.stage == .finished(.stepLimit) && store.state.steps.count == Feature.maximumSteps)
        await store.finish()
    }

    @Test func aFailedLookCanBeRepeated() async {
        let world = World([Self.step("Click New")])
        let fails = LockIsolated(true)
        let store = makeStore(world) { dependencies in
            let ask = dependencies.screenGuideModel.ask
            dependencies.screenGuideModel.ask = { request in
                if fails.value { throw ScreenGuideFailure.requestFailed }
                return try await ask(request)
            }
        }
        await start(store)
        #expect(store.state.stage == .paused(.failed(.requestFailed)))
        fails.setValue(false)
        await store.send(.nextTapped(1))
        await store.receive(\.looked)
        #expect(store.state.step?.instruction == "Click New")
        await store.send(.stopTapped)
    }

    @Test func waitingAndTheWholeLessonAreLimited() async {
        let clock = TestClock()
        let store = makeStore(World([Self.step("Click New")]), clock: clock)
        await start(store)
        await clock.advance(by: Feature.waitLimit)
        await store.receive(\.expired)
        #expect(store.state.stage == .finished(.expired))
        await store.finish()

        let slow = makeStore(World([""]), clock: clock) { $0.screenGuideModel.ask = { _ in try await Task.never() } }
        await slow.send(.startTapped)
        await clock.advance(by: Feature.lookLimit)
        await slow.receive(\.outOfTime)
        #expect(slow.state.stage == .paused(.failed(.timedOut)))
        await slow.send(.timeIsUp)
        #expect(slow.state.stage == .finished(.timeLimit))
        await slow.finish()
    }

    @Test func withoutConsentNothingIsSent() async {
        let world = World([Self.step("A")])
        let store = makeStore(world) { $0.screenGuidePreferences.hasConsent = { _ in false } }
        await start(store)
        #expect(store.state.stage == .finished(.notAllowed) && world.prompts.value.isEmpty)
    }

    @Test func theStepsAreNeverSentToAnotherProvider() async {
        let world = World([Self.step("Click New"), Self.step("Click Save")])
        let provider = LockIsolated("claude")
        let store = makeStore(world) {
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: provider.value, displayName: "") }
        }
        await start(store)
        provider.setValue("gemini")
        await store.send(.nextTapped(1))
        await store.receive(\.looked)
        #expect(store.state.stage == .finished(.notAllowed) && world.prompts.value.count == 1)
        await store.finish()
    }

    @Test func instructionsAreReadAloudAndAStopIsSilent() async {
        let world = World([Self.step("Click New")])
        let store = makeStore(world) {
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideSpeaker.speak = { text in world.spoken.withValue { $0.append(text) } }
        }
        await start(store)
        while world.spoken.value.isEmpty { await Task.yield() }
        await store.send(.stopTapped)
        await store.finish()
        #expect(world.spoken.value == ["Click New"] && store.state.stage == .finished(.stopped))
    }

    @Test func voiceOverHearsTheNameOfTheControl() {
        var state = Feature.State(goal: "")
        var step = TeachFixture.step()
        step.aim.roleDescription = "button"
        step.needsCaution = true
        state.stage = .showing(step)
        let text = ScreenGuideTeachReport.announcement(for: state)
        #expect(text?.contains("Click New") == true && text?.hasSuffix("New, button") == true)
    }
}
