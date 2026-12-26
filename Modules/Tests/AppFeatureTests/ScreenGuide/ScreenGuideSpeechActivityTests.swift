import Testing
@testable import AppFeature

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideSpeechActivityTests {
    @Test func aPauseBetweenSentencesIsStillSpeech() async throws {
        let activity = ScreenGuideSpeechActivity(tail: .milliseconds(50))
        var changes = activity.stream().makeAsyncIterator()
        let first = await changes.next()
        #expect(first == false)
        activity.set(true)
        let second = await changes.next()
        #expect(second == true)
        activity.set(false)
        activity.set(true)
        // Longer than the tail, which must not end speech that has gone on.
        try await Task.sleep(for: .milliseconds(120))
        #expect(activity.isActive)
        activity.set(false)
        // The room still answers.
        #expect(activity.isActive)
        // Were the pause told, this would be it, and the speech after it would follow.
        let third = await changes.next()
        #expect(third == false && !activity.isActive)
    }

    @Test func whoeverListensLaterHearsWhatIsTrueNow() async {
        let activity = ScreenGuideSpeechActivity(tail: .milliseconds(10))
        activity.set(true)
        var early = activity.stream().makeAsyncIterator()
        var late = activity.stream().makeAsyncIterator()
        let values = (await early.next(), await late.next())
        #expect(values.0 == true && values.1 == true)
        activity.set(false)
        let ends = (await early.next(), await late.next())
        #expect(ends.0 == false && ends.1 == false)
    }
}
