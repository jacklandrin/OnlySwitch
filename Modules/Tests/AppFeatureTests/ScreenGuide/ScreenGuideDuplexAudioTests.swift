import AVFoundation
import Testing
@testable import AppFeature

/// Without a microphone or a loudspeaker.
struct ScreenGuideDuplexAudioTests {
    @Test func theRingKeepsTheOrderAndFillsUpWithSilence() {
        let ring = ScreenGuideSampleRing(capacity: 4)
        #expect(ring.write([1, 2, 3], count: 3) == 3)
        var target = [Float](repeating: 9, count: 2)
        var count = ring.read(&target, count: 2)
        #expect(count == 2 && target == [1, 2])
        // Around the end, and no more than there is room for.
        #expect(ring.write([4, 5, 6, 7], count: 4) == 3)
        target = [Float](repeating: 9, count: 6)
        count = ring.read(&target, count: 6)
        #expect(count == 4 && target == [3, 4, 5, 6, 0, 0] && ring.count == 0)
        ring.write([1], count: 1)
        ring.clear()
        #expect(ring.count == 0)
    }

    @Test func theLevelIsThatOfWhatWasRead() {
        let ring = ScreenGuideSampleRing(capacity: 8)
        ring.write([1, -1], count: 2)
        var target = [Float](repeating: 0, count: 2)
        ring.read(&target, count: 2)
        #expect(ring.takeLevel() == 0 && ring.takeLevel() == -120)
        ring.read(&target, count: 2)
        #expect(ring.takeLevel() == -120)
    }

    @Test(.timeLimit(.minutes(1))) func aTextBecomesSoundThatEnds() async {
        let chunks = await ScreenGuideSpeechRenderer.render(AVSpeechUtterance(string: "Hello, this is a test."))
        var count = 0, loudest: Float = 0
        for await chunk in chunks { count += chunk.count; loudest = max(loudest, chunk.map(abs).max() ?? 0) }
        #expect((0.5...6).contains(Double(count) / ScreenGuideDuplexUnit.sampleRate) && loudest > 0.05)
    }

    @Test func itsWordsAreRememberedForAMoment() {
        let words = ScreenGuideSpokenWords()
        #expect(words.recent == nil && !words.isSpeaking)
        words.begin("One.")
        words.end()
        words.begin("Two.")
        #expect(words.recent?.contains("One. Two.") == true)
    }

    /// Nobody has opened it.
    @Test func withoutASessionThereIsNoOtherMicrophone() async throws {
        let hub = ScreenGuideDuplexHub()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        #expect(try await hub.microphone(format, onBuffer: { _ in }, onFailure: { _ in }) == nil)
        #expect(await hub.play(AsyncStream { $0.finish() }) == .interrupted && !hub.status.withLock(\.isRunning))
    }
}
