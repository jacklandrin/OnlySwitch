import Foundation
import Testing
@testable import ScreenGuide

/// The model's service turns requests down for now.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActBusyTests {
    /// Second by second, because the pause can begin a moment after it is shown.
    private func passPause(_ run: ActRun, until request: Int) async {
        for _ in 0..<60 where run.model.requests.value.count < request { await run.advance(.seconds(1)) }
        await run.asked(request)
        await run.settle()
    }

    @Test func theRunWaitsAndAsksAgain() async {
        let run = ActRun()
        await run.start()
        run.model.fail(.rateLimited)
        await run.until("the pause") { run.store.state.isModelBusy }
        #expect(run.stage == .looking && run.end == nil)
        await run.advance(.seconds(4))
        #expect(run.model.requests.value.count == 1)
        await passPause(run, until: 2)
        // Read again, but still the same look.
        #expect(run.world.looks == 2 && run.store.state.generation == 1 && !run.store.state.isModelBusy)
        run.model.write(lines: ActWorld.press(ActWorld.one), to: 2)
        await run.pass(1, 0)
        #expect(!run.store.state.isModelBusy && run.world.performed == ["1.0 One"])
        await run.close()
    }

    @Test func itGivesUpAfterTheLastPause() async {
        let run = ActRun()
        await run.start()
        // Nothing changes meanwhile, which must not count as going nowhere.
        for index in ScreenGuideActLooker.busyPauses.indices {
            run.model.fail(.rateLimited, index + 1)
            await run.until("the pause") { run.store.state.isModelBusy }
            await passPause(run, until: index + 2)
            #expect(!run.store.state.isModelBusy)
        }
        run.model.fail(.rateLimited, ScreenGuideActLooker.busyPauses.count + 1)
        await run.ended(.model(.rateLimited))
    }

    @Test func aUsedUpLimitEndsTheRunAtOnce() async {
        let run = ActRun()
        await run.start()
        run.model.fail(.usageLimitReached)
        await run.ended(.model(.usageLimitReached))
        #expect(run.model.requests.value.count == 1)
    }

    @Test func stoppingWhileItWaitsAsksNoMore() async {
        let run = ActRun()
        await run.start()
        run.model.fail(.rateLimited)
        await run.until("the pause") { run.store.state.isModelBusy }
        await run.store.send(.stopTapped)
        await run.ended(.stopped)
        await run.advance(.seconds(60))
        #expect(run.model.requests.value.count == 1)
    }

    @Test func stepsThatArrivedAreStillTaken() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: ActWorld.press(ActWorld.one))
        await run.until("the preview") { run.isPreviewing }
        run.model.fail(.rateLimited)
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.world.looks == 2 && run.end == nil)
        await run.close()
    }
}
