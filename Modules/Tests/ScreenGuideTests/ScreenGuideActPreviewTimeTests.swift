import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Only until one preview has ended is a step shown for the longer time.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActPreviewTimeTests {
    private typealias World = ActWorld
    private typealias ID = ScreenGuideStep.ID
    private typealias Feature = ScreenGuideActFeature

    /// The step is shown for exactly this time, and then runs.
    private func expectPreview(
        _ run: ActRun, _ id: ID, _ time: Duration, sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        await run.until("preview of \(id)", sourceLocation: sourceLocation) { run.isPreviewing && run.shown == id }
        let deeds = run.world.deeds
        await run.advance(time - .milliseconds(1))
        #expect(run.isPreviewing && run.shown == id && run.world.deeds == deeds, sourceLocation: sourceLocation)
        await run.advance(.milliseconds(1))
        await run.until("step \(id)", sourceLocation: sourceLocation) { run.world.deeds.count == deeds.count + 1 }
        #expect(run.store.state.hasShownStep, sourceLocation: sourceLocation)
        await run.settle()
    }

    @Test func aMessageDoesNotBringTheLongerTimeBack() async {
        let run = ActRun()
        await run.start()
        #expect(!run.store.state.hasShownStep)
        run.model.write(lines: World.press(World.one))
        await expectPreview(run, ID(1), .milliseconds(1500))
        await run.store.send(.heard("Add a title"))
        await run.asked(2)
        run.reply(2, World.press(World.two))
        await expectPreview(run, ID(2), .milliseconds(400))
        await run.close()
    }

    @Test func openingAnAppCounts() async {
        let run = ActRun.on(.mac())
        await run.start()
        run.reply(1, SkyFixture.open("Calculator"))
        await expectPreview(run, ID(1), .milliseconds(1500))
        await run.looked(2)
        run.reply(2, World.press(World.one))
        await expectPreview(run, ID(2), .milliseconds(400))
        await run.close()
    }

    @Test func aPreviewThatWasCutShortByTheWindowDoesNotCount() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.until("the preview") { run.isPreviewing }
        run.world.windowFrame.setValue(ActFixture.frame.offsetBy(dx: 50, dy: 0))
        await run.advance(Feature.watchInterval)
        await run.asked(2)
        run.world.windowFrame.setValue(ActFixture.frame)
        #expect(!run.store.state.hasShownStep && run.world.performed.isEmpty)
        run.reply(2, World.press(World.one))
        await expectPreview(run, ID(2), .milliseconds(1500))
        await run.close()
    }

    @Test func aPreviewThatWasCutShortByTheTalkKeyDoesNotCount() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.until("the preview") { run.isPreviewing }
        await run.advance(.seconds(1))
        await run.store.send(.holding(true))
        // The last tick, on its way when the key went down.
        await run.store.send(.previewEnded(ID(1)))
        #expect(!run.store.state.hasShownStep)
        await run.store.send(.holding(false))
        await expectPreview(run, ID(1), .milliseconds(1500))
        await run.close()
    }

    /// A link is confirmed, and scrolling is not shown first.
    @Test(arguments: [World.press(World.link), World.scroll])
    func aStepWithoutAPreviewDoesNotCount(line: String) async {
        let run = ActRun()
        await run.start()
        run.reply(1, line)
        if line == World.scroll {
            await run.until("the scroll") { run.world.performed == ["1.0 List"] }
        } else {
            await run.confirm(1, 0)
        }
        await run.asked(2)
        #expect(!run.store.state.hasShownStep)
        run.reply(2, World.press(World.one))
        await expectPreview(run, ID(2), .milliseconds(1500))
        await run.close()
    }
}
