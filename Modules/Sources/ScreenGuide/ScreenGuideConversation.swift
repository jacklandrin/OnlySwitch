import Foundation

/// One answered question. Kept only in memory while the panel is open, and never logged.
public struct ScreenGuideTurn: Equatable, Sendable {
    public var question: String
    public var answer: String
    /// Who has seen this turn. It is sent to nobody else.
    var destinationID: String
}

/// Which earlier turns go along with the next question.
enum ScreenGuideConversation {
    static let maximumTurns = 6
    static let questionLimit = 500
    static let answerLimit = 1000
    /// For all turns together. Small, because some local models have room for only 4096 tokens, picture included.
    static let totalLimit = 3000

    /// Forgets turns that another model provider or host has seen.
    static func adding(_ turn: ScreenGuideTurn, to turns: [ScreenGuideTurn]) -> [ScreenGuideTurn] {
        (turns.filter { $0.destinationID == turn.destinationID } + [turn]).suffix(maximumTurns)
    }

    /// Oldest first. The newest turns win when there is too much.
    static func sent(_ turns: [ScreenGuideTurn], to destinationID: String) -> [ScreenGuideTurn] {
        var room = totalLimit
        var result: [ScreenGuideTurn] = []
        for var turn in turns.reversed() where turn.destinationID == destinationID {
            turn.question = ScreenGuideData.limited(turn.question, to: questionLimit)
            turn.answer = ScreenGuideData.limited(turn.answer, to: answerLimit)
            room -= turn.question.unicodeScalars.count + turn.answer.unicodeScalars.count
            guard room >= 0 else { break }
            result.insert(turn, at: 0)
        }
        return result
    }
}

/// Text from the screen or from earlier replies, made safe to put into a prompt.
enum ScreenGuideData {
    static func limited(_ text: String, to limit: Int = 200) -> String {
        // In scalars, because one visible character can carry any number of combining marks.
        let start = text.unicodeScalars.prefix(limit + 1)
        return start.count > limit ? String(start.dropLast()) + "…" : text
    }

    /// JSON escapes line breaks, and "/" as "\/", so such text can neither add a line nor close its section.
    static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
