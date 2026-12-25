import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import AppFeature
@testable import ScreenGuide

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteSkywalkVoiceControllerTests {
    private typealias Inbox = RemoteSkywalkInbox.Item
    private nonisolated static let chunk = Data(count: RemoteSkywalkVoiceLimits.chunkBytes)

    /// Skywalk as it answers while nothing goes wrong.
    @MainActor
    private final class FakeSkywalk {
        var calls: [String] = []
        var isLocked = false
        var progress: ScreenGuideRemoteVoice?

        var client: RemoteSkywalkVoiceController.Skywalk {
            .init(
                isLocked: { self.isLocked },
                press: { self.calls.append("press"); self.progress = .listening },
                release: { self.calls.append("release"); self.progress = .transcribing },
                cancel: { self.calls.append("cancel"); self.progress = .cancelled },
                progress: { self.progress }
            )
        }
    }

    /// One paired phone, one utterance after the other.
    private struct Phone {
        let session = UUID()
        let statuses = LockIsolated<[RemoteSkywalkVoiceStatus]>([])

        func says(_ content: RemoteSkywalkVoiceMessage.Content, _ id: UUID) -> Inbox {
            .message(sessionID: session, .init(utteranceID: id, content: content), { [statuses] status in
                statuses.withValue { $0.append(status) }
            })
        }
        func states(_ id: UUID) -> [RemoteSkywalkVoiceState] { statuses.value.filter { $0.utteranceID == id }.map(\.state) }
    }

    private let skywalk = FakeSkywalk()
    private let audio = ScreenGuideRemoteAudio()
    private let clock = TestClock()
    private let phone = Phone()
    private let id = UUID()

    private func makeController() -> RemoteSkywalkVoiceController {
        RemoteSkywalkVoiceController(skywalk: skywalk.client, audio: audio, clock: clock)
    }

    /// Lets the watchdog be set, or act.
    private func settle() async { for _ in 0..<5 { await Task.megaYield() } }

    private func pass(_ duration: Duration) async {
        await settle()
        await clock.advance(by: duration)
        await settle()
    }

    private func received(_ stream: AsyncStream<Data>) async -> [Data] {
        var chunks: [Data] = []
        for await chunk in stream { chunks.append(chunk) }
        return chunks
    }

    @Test func aWholeUtterance() async {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        let heard = audio.stream()
        controller.receive(phone.says(.audio(Data([1, 0])), id))
        controller.receive(phone.says(.audio(Data([2, 0])), id))
        controller.receive(phone.says(.end, id))
        #expect(phone.states(id) == [.listening, .transcribing])
        skywalk.progress = .finished
        controller.update()
        #expect(phone.states(id) == [.listening, .transcribing, .finished])
        #expect(skywalk.calls == ["press", "release"])
        #expect(await received(heard) == [Data([1, 0]), Data([2, 0])])
    }

    /// After a stall the end and the next beginning can arrive together.
    @Test func theEndOfOneUtteranceDoesNotEndTheNext() async {
        let controller = makeController(), second = UUID()
        controller.receive(phone.says(.begin, id))
        let first = audio.stream()
        controller.receive(phone.says(.audio(Data([1, 0])), id))
        controller.receive(phone.says(.end, id))
        // Nothing else has to run for the first to be complete.
        #expect(await received(first) == [Data([1, 0])])
        controller.receive(phone.says(.begin, second))
        let next = audio.stream()
        controller.update()
        controller.receive(phone.says(.audio(Data([2, 0])), second))
        controller.receive(phone.says(.end, second))
        #expect(await received(next) == [Data([2, 0])])
    }

    /// Skywalk's own limit ends a recording while audio is still on its way.
    @Test func lateAudioAfterTheMacsLimitDoesNotCancelTheWords() async {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        skywalk.progress = .transcribing
        controller.update()
        controller.receive(phone.says(.audio(Self.chunk), id))
        await pass(RemoteSkywalkVoiceController.patience)
        controller.receive(.sessionEnded(phone.session))
        #expect(skywalk.calls == ["press"] && phone.states(id) == [.listening, .transcribing])
    }

    @Test func statusesAreNotRepeated() {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        for _ in 0..<3 { controller.update() }
        #expect(phone.states(id) == [.listening])
    }

    @Test func theFirstDeviceWins() async {
        let controller = makeController(), other = Phone(), otherID = UUID()
        controller.receive(phone.says(.begin, id))
        let heard = audio.stream()
        controller.receive(other.says(.begin, otherID))
        #expect(other.states(otherID) == [.failed(.busy)] && skywalk.calls == ["press"])
        // What it sends all the same is not heard, and does not end the other's.
        controller.receive(other.says(.audio(Data([9, 9])), otherID))
        controller.receive(other.says(.end, otherID))
        controller.receive(other.says(.cancel, otherID))
        controller.receive(.sessionEnded(other.session))
        #expect(skywalk.calls == ["press"] && phone.states(id) == [.listening])
        controller.receive(phone.says(.audio(Data([1, 0])), id))
        controller.receive(phone.says(.end, id))
        // Still busy while the words are being recognized.
        let early = UUID()
        controller.receive(other.says(.begin, early))
        #expect(other.states(early) == [.failed(.busy)])
        skywalk.progress = .finished
        controller.update()
        #expect(await received(heard) == [Data([1, 0])])
        let later = UUID()
        controller.receive(other.says(.begin, later))
        #expect(other.states(later) == [.listening] && skywalk.calls == ["press", "release", "press"])
    }

    /// The Mac's own key is down, or a lesson is running.
    @Test func aBusySkywalkFreesTheControllerAtOnce() {
        let busy = RemoteSkywalkVoiceController.Skywalk(
            isLocked: { false }, press: { skywalk.progress = .busy }, release: { Issue.record("Not its recording") },
            cancel: { Issue.record("Not its recording") }, progress: { skywalk.progress }
        )
        let controller = RemoteSkywalkVoiceController(skywalk: busy, audio: audio, clock: clock)
        controller.receive(phone.says(.begin, id))
        controller.receive(phone.says(.audio(Self.chunk), id))
        controller.receive(phone.says(.end, id))
        controller.receive(phone.says(.cancel, id))
        controller.receive(.sessionEnded(phone.session))
        #expect(phone.states(id) == [.failed(.busy)])
    }

    /// The words before may still be waiting for the recognizer.
    @Test(arguments: [true, false])
    func aRefusedPressTouchesNoEarlierAudio(isSamePhone: Bool) async {
        let isRefusing = LockIsolated(false)
        var client = skywalk.client
        client.isRefusing = { isRefusing.value }
        let controller = RemoteSkywalkVoiceController(skywalk: client, audio: audio, clock: clock)
        let other = isSamePhone ? phone : Phone(), otherID = UUID()
        controller.receive(phone.says(.begin, id))
        controller.receive(phone.says(.audio(Data([1, 0])), id))
        controller.receive(phone.says(.end, id))
        // A lost session frees the controller, but what was said is still to be answered.
        if !isSamePhone { controller.receive(.sessionEnded(phone.session)) }
        let heard = audio.stream()
        isRefusing.setValue(true)
        controller.receive(other.says(.begin, otherID))
        controller.receive(other.says(.audio(Data([9, 9])), otherID))
        #expect(other.states(otherID) == [.failed(.busy)] && skywalk.calls == ["press", "release"])
        audio.finish()
        #expect(await received(heard) == [Data([1, 0])])
        // The earlier words are still reported to the phone that said them.
        if isSamePhone {
            skywalk.progress = .finished
            controller.update()
            #expect(phone.states(id) == [.listening, .transcribing, .finished])
        }
    }

    @Test func lockedMacRefuses() {
        skywalk.isLocked = true
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        controller.receive(phone.says(.audio(Self.chunk), id))
        controller.receive(phone.says(.end, id))
        #expect(phone.states(id) == [.failed(.locked)] && skywalk.calls.isEmpty)
    }

    @Test func lockedMeanwhile() async {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        skywalk.progress = .interrupted
        controller.update()
        #expect(phone.states(id) == [.listening, .failed(.locked)])
        controller.receive(phone.says(.audio(Self.chunk), id))
        controller.receive(phone.says(.end, id))
        await pass(.seconds(10))
        #expect(skywalk.calls == ["press"] && phone.states(id).count == 2)
        #expect(await received(audio.stream()).isEmpty)
    }

    // MARK: Watchdog

    @Test func silenceOnTheLineEndsTheRecording() async {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        await pass(RemoteSkywalkVoiceController.patience - .milliseconds(1))
        #expect(skywalk.calls == ["press"])
        await pass(.milliseconds(1))
        // Cancelled, not released: a part of a question is not asked.
        #expect(skywalk.calls == ["press", "cancel"] && phone.states(id) == [.listening, .failed(.interrupted)])
        controller.receive(phone.says(.end, id))
        #expect(skywalk.calls == ["press", "cancel"])
    }

    @Test func eachChunkKeepsItAlive() async {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        for _ in 0..<5 {
            await pass(.seconds(2))
            controller.receive(phone.says(.audio(Self.chunk), id))
        }
        #expect(skywalk.calls == ["press"])
        controller.receive(phone.says(.end, id))
        // Recognizing may take longer than the phone may be silent.
        await pass(.seconds(10))
        #expect(skywalk.calls == ["press", "release"] && phone.states(id) == [.listening, .transcribing])
    }

    // MARK: Limits

    @Test(arguments: [0, 3, RemoteSkywalkVoiceLimits.maximumChunkBytes + 2])
    func aBrokenChunk(count: Int) {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        controller.receive(phone.says(.audio(Data(count: count)), id))
        #expect(skywalk.calls == ["press", "cancel"] && phone.states(id) == [.listening, .failed(.failed)])
    }

    @Test func tooMuchAudioEndsTheUtterance() async {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        let heard = audio.stream()
        for _ in 0..<120 { controller.receive(phone.says(.audio(Data(count: 16_000)), id)) }
        #expect(skywalk.calls == ["press"])
        for _ in 0..<2 { controller.receive(phone.says(.audio(Self.chunk), id)) }
        #expect(skywalk.calls == ["press", "release"] && phone.states(id) == [.listening, .transcribing])
        skywalk.progress = .finished
        controller.update()
        #expect(await received(heard).reduce(0) { $0 + $1.count } == RemoteSkywalkVoiceLimits.maximumUtteranceBytes)
    }

    // MARK: Endings

    @Test func cancelNeedsNoAnswer() async {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        controller.receive(phone.says(.cancel, id))
        controller.update()
        await pass(.seconds(10))
        #expect(skywalk.calls == ["press", "cancel"] && phone.states(id) == [.listening])
    }

    @Test func aLostSessionCancelsWhatIsUnfinished() async {
        let controller = makeController()
        controller.receive(phone.says(.begin, id))
        controller.receive(phone.says(.audio(Self.chunk), id))
        controller.receive(.sessionEnded(phone.session))
        #expect(skywalk.calls == ["press", "cancel"])
        controller.receive(.sessionEnded(phone.session))
        await pass(.seconds(10))
        #expect(skywalk.calls == ["press", "cancel"])
    }

    /// People put the phone away after speaking.
    @Test func aLostSessionKeepsWhatWasSaidCompletely() {
        let controller = makeController(), other = Phone(), otherID = UUID()
        controller.receive(phone.says(.begin, id))
        controller.receive(phone.says(.end, id))
        controller.receive(.sessionEnded(phone.session))
        skywalk.progress = .finished
        controller.update()
        #expect(skywalk.calls == ["press", "release"] && phone.states(id) == [.listening, .transcribing])
        controller.receive(other.says(.begin, otherID))
        #expect(other.states(otherID) == [.listening])
    }

    @Test func theSamePhoneStartsOver() async {
        let controller = makeController(), second = UUID()
        controller.receive(phone.says(.begin, id))
        controller.receive(phone.says(.audio(Data([1, 0])), id))
        controller.receive(phone.says(.begin, second))
        #expect(skywalk.calls == ["press", "cancel", "press"])
        let heard = audio.stream()
        controller.receive(phone.says(.audio(Data([1, 0])), id))
        controller.receive(phone.says(.end, id))
        controller.receive(phone.says(.audio(Data([2, 0])), second))
        controller.receive(phone.says(.end, second))
        audio.finish()
        #expect(await received(heard) == [Data([2, 0])])
        #expect(skywalk.calls == ["press", "cancel", "press", "release"])
        #expect(phone.states(id) == [.listening] && phone.states(second) == [.listening, .transcribing])
    }

    @Test func lateMessagesAreIgnored() {
        let controller = makeController()
        for content in [RemoteSkywalkVoiceMessage.Content.audio(Self.chunk), .end, .cancel] { controller.receive(phone.says(content, id)) }
        #expect(skywalk.calls.isEmpty)
        controller.receive(phone.says(.begin, id))
        for content in [RemoteSkywalkVoiceMessage.Content.end, .cancel] { controller.receive(phone.says(content, UUID())) }
        #expect(skywalk.calls == ["press"] && phone.states(id) == [.listening])
    }

    @Test(arguments: [
        (ScreenGuideRemoteVoice.listening, RemoteSkywalkVoiceState.listening), (.transcribing, .transcribing), (.finished, .finished),
        (.cancelled, .failed(.interrupted)), (.busy, .failed(.busy)), (.notReady, .failed(.notReady)), (.interrupted, .failed(.locked)),
        (.failed(.noSpeech), .failed(.noSpeech)), (.failed(.recordingFailed), .failed(.failed)),
    ])
    func everyOutcomeHasAStatus(voice: ScreenGuideRemoteVoice, state: RemoteSkywalkVoiceState) {
        #expect(RemoteSkywalkVoiceState(voice) == state)
    }

    // MARK: Together with Skywalk itself

    enum Ending: CaseIterable { case complete, lostAfterwards, lostMeanwhile, silent, cancelled }

    /// Whatever the recognizer makes of the first half of a sentence, no model is asked it.
    @Test(arguments: Ending.allCases)
    func onlyACompleteQuestionIsAsked(ending: Ending) async {
        let asked = LockIsolated(0), audio = self.audio
        let store = Store(initialState: ScreenGuideFeature.State()) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .incrementing
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideModel.stream = { _ in
                asked.withValue { $0 += 1 }
                return AsyncThrowingStream { $0.yield(.completed(#"{"answer":"A note"}"#)); $0.finish() }
            }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { false }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.frontContext = { nil }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: .zero) }
            $0.screenGuideScreen.windowFrame = { _ in .zero }
            $0.screenGuideVoice.readiness = { _ in .ready(ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)) }
            $0.screenGuideVoice.listen = { _, _ in
                AsyncThrowingStream { continuation in
                    Task {
                        for await _ in audio.stream() {}
                        continuation.yield(.finished("Delete all my"))
                        continuation.finish()
                    }
                }
            }
            $0.screenGuideVoice.finish = { _ in audio.finish() }
        }
        let context = ScreenGuideContext(pid: 42, appName: "Notes", windowID: 7, displayID: 1)
        let controller = RemoteSkywalkVoiceController(
            skywalk: .init(
                isLocked: { false }, press: { _ = store.send(.voice(.pressed(context, from: .remote))) },
                release: { _ = store.send(.voice(.remoteReleased)) }, cancel: { _ = store.send(.voice(.remoteCancelled)) },
                progress: { store.remoteVoice }
            ),
            audio: audio, clock: clock
        )
        controller.receive(phone.says(.begin, id))
        controller.receive(phone.says(.audio(Self.chunk), id))
        await settle()
        switch ending {
        case .complete, .lostAfterwards: controller.receive(phone.says(.end, id))
        case .lostMeanwhile: controller.receive(.sessionEnded(phone.session))
        case .silent: await pass(RemoteSkywalkVoiceController.patience)
        case .cancelled: controller.receive(phone.says(.cancel, id))
        }
        if ending == .lostAfterwards { controller.receive(.sessionEnded(phone.session)) }
        if [.complete, .lostAfterwards].contains(ending) {
            let deadline = ContinuousClock.now + .seconds(5)
            while store.phase != .answered("A note"), ContinuousClock.now < deadline { await Task.yield() }
            controller.update()
            #expect(store.phase == .answered("A note") && asked.value == 1)
            #expect(phone.states(id) == [.listening, .transcribing] + (ending == .complete ? [.finished] : []))
        } else {
            await settle()
            #expect(asked.value == 0 && store.context == nil && store.question.isEmpty)
        }
    }
}
