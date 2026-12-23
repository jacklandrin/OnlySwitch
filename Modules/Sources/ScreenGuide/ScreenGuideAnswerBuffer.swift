import os

/// A reply while it arrives. Pieces come faster than they are worth showing, so they are collected here.
final class ScreenGuideAnswerBuffer: Sendable {
    struct Update: Equatable, Sendable {
        /// Everything that may be shown so far.
        var text: String
        /// What became ready to be read aloud.
        var sentences: [String]
    }

    private struct Contents {
        var reply = ""
        var extractor = ScreenGuideAnswerExtractor()
        var splitter = ScreenGuideSentenceSplitter()
        var shown = ""
        var isUpdateDue = false
        var events = 0
        var visible: String { ScreenGuideReplyParser.partialAnswer(extractor.answer) }
    }

    private let contents = OSAllocatedUnfairLock(initialState: Contents())

    /// True when the caller should ask for an update in a moment. Until then further pieces only collect.
    func add(_ event: ScreenGuideModelEvent) -> Bool {
        contents.withLock { contents in
            contents.events += 1
            switch event {
            case .working: return false
            case let .text(piece):
                contents.reply += piece
                contents.extractor.append(piece)
            case let .completed(reply):
                if !reply.isEmpty { contents.reply = reply }
                return false
            }
            guard !contents.isUpdateDue, contents.visible != contents.shown else { return false }
            contents.isUpdateDue = true
            return true
        }
    }

    /// Nil when there is nothing new to show.
    func update() -> Update? {
        contents.withLock { contents in
            contents.isUpdateDue = false
            let text = contents.visible
            guard text != contents.shown else { return nil }
            contents.shown = text
            return Update(text: text, sentences: contents.splitter.sentences(in: text))
        }
    }

    /// What is left to read aloud of the final answer.
    func finish(_ answer: String) -> [String] { contents.withLock { $0.splitter.finish(answer) } }

    var reply: String { contents.withLock(\.reply) }
    /// Counts what arrived, so that a reply that has stopped can be noticed.
    var progress: (events: Int, hasText: Bool) { contents.withLock { ($0.events, !$0.shown.isEmpty) } }
}
