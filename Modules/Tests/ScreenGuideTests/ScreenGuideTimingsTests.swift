import ComposableArchitecture
import Testing
@testable import ScreenGuide

struct ScreenGuideTimingsTests {
    @Test func nothingMeasuredSaysNothing() {
        let timings = ScreenGuideTimings()
        #expect(timings.summary == "")
        #expect(ScreenGuideTimedPart.allCases.allSatisfy { timings[$0] == nil })
    }

    /// Lines in the log can only be compared when the order never depends on what finished first.
    @Test func theSummaryHasAFixedOrder() {
        var timings = ScreenGuideTimings()
        for (index, part) in ScreenGuideTimedPart.allCases.enumerated().reversed() { timings.add(part, .milliseconds(index + 1)) }
        #expect(timings.summary == """
        capture 1 ms, firstText 2 ms, reply 3 ms, window 4 ms, menus 5 ms, stepCapture 6 ms, perform 7 ms, check 8 ms, preview 9 ms
        """)
    }

    @Test func onlyMeasuredPartsAreNamed() {
        var timings = ScreenGuideTimings()
        timings.add(.reply, .milliseconds(3400))
        timings.add(.capture, .milliseconds(120))
        #expect(timings.summary == "capture 120 ms, reply 3400 ms")
        #expect(timings[.reply] == .milliseconds(3400))
        #expect(timings[.check] == nil)
    }

    /// A look can ask the model twice. Parts of a millisecond must not get lost between the two.
    @Test func aPartThatComesTwiceAddsUp() {
        var timings = ScreenGuideTimings()
        timings.add(.reply, .microseconds(600))
        timings.add(.reply, .microseconds(600))
        timings.add(.check, .milliseconds(5))
        #expect(timings[.reply] == .microseconds(1200))
        #expect(timings.summary == "reply 1 ms, check 5 ms")
    }

    @Test(arguments: [
        (Duration.zero, "check 0 ms"), (.microseconds(999), "check 0 ms"), (.microseconds(1999), "check 1 ms"),
        (.seconds(3) + .microseconds(400_900), "check 3400 ms"), (.seconds(125), "check 125000 ms"),
    ])
    func millisecondsAreWholeAndRoundedDown(duration: Duration, summary: String) {
        var timings = ScreenGuideTimings()
        timings.add(.check, duration)
        #expect(timings.summary == summary)
        // Measured as nothing is not the same as not measured.
        #expect(timings[.check] == duration)
    }

    @Test func aStopwatchCountsFromItsStartAndGoesOn() async {
        let clock = TestClock()
        await clock.advance(by: .seconds(10))
        let elapsed = screenGuideStopwatch(clock)
        #expect(elapsed() == .zero)
        await clock.advance(by: .milliseconds(1500))
        #expect(elapsed() == .milliseconds(1500))
        // Reading it does not start it again.
        await clock.advance(by: .milliseconds(250))
        #expect(elapsed() == .milliseconds(1750))
    }

    @Test func stopwatchesDoNotShareTheirStart() async {
        let clock = TestClock()
        let first = screenGuideStopwatch(clock)
        await clock.advance(by: .milliseconds(100))
        let second = screenGuideStopwatch(clock)
        await clock.advance(by: .milliseconds(20))
        #expect(first() == .milliseconds(120))
        #expect(second() == .milliseconds(20))
    }
}
