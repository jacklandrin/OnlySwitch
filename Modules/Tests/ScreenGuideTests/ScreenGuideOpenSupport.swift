import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// A panel whose microphone can stay open.
extension InstantPanel {
    /// The setting is on and the model is one that continuous conversation works with.
    static func open(
        model: ScreenGuideModelChoice = ModelFixture.codex, change: (inout Feature.State) -> Void = { _ in }
    ) -> InstantPanel {
        let world = InstantWorld()
        world.readiness.setValue(.ready(ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)))
        world.speaks.setValue(false)
        world.opens.setValue(true)
        world.select(model)
        return InstantPanel(world, change: change)
    }

    /// A run that waits for its model.
    nonisolated static func run(_ state: inout Feature.State) {
        state.phase = .answered("I can do that.")
        var act = ScreenGuideActFeature.State(context: ActFixture.context, goal: "Make a note", isUnattended: true)
        act.run = UUID(0)
        act.stage = .looking
        act.generation = 1
        state.act = act
        state.interjection = ScreenGuideInterjection()
    }

    /// Shorter than a question.
    func tap() async {
        await store.send(.voice(.pressed(InstantWorld.safari)))
        await settle()
        await store.send(.voice(.released))
        await settle()
    }

    /// Words arrive, but the sentence goes on.
    func begin(_ words: String) async {
        world.speech.continuation.yield(.started)
        world.speech.continuation.yield(.partial(words))
        await settle()
    }

    /// Nothing more is said for a while, which ends the sentence that `begin` began.
    func pause(_ words: String, for time: Duration = Feature.sentencePause, sourceLocation: SourceLocation = #_sourceLocation) async {
        let speech = world.speech.continuation
        let finished = world.count("finish")
        await world.clock.advance(by: time)
        await settle()
        #expect(world.count("finish") == finished + 1, "The sentence did not end", sourceLocation: sourceLocation)
        speech.yield(.finished(words))
        speech.finish()
        await settle()
    }

    /// A whole sentence to the open microphone.
    func say(_ words: String, pause time: Duration = Feature.sentencePause, sourceLocation: SourceLocation = #_sourceLocation) async {
        await begin(words)
        await pause(words, for: time, sourceLocation: sourceLocation)
    }

    /// A whole sentence with the talk key held.
    func hold(_ words: String, whileSpeaking: () async -> Void = {}) async {
        await store.send(.voice(.pressed(InstantWorld.safari)))
        await settle()
        await begin(words)
        await world.clock.advance(by: Feature.minimumHold)
        await settle()
        await whileSpeaking()
        await store.send(.voice(.released))
        await settle()
        world.speech.continuation.yield(.finished(words))
        await settle()
    }

    /// Listening, in the state and in fact.
    var isListening: Bool { state.open?.stage == .listening && world.recordings.value == 1 }

    /// No session, no microphone and nothing left that belongs to it.
    func expectClosed(_ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(state.open == nil && !state.isOpenLive, comment, sourceLocation: sourceLocation)
        #expect(world.recordings.value == 0, comment, sourceLocation: sourceLocation)
        #expect(world.speechActivity.count == 0 && world.changes.count == 0 && world.duplex.count == 0, comment, sourceLocation: sourceLocation)
    }
}
