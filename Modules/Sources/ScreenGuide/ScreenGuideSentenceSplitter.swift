import Foundation
import NaturalLanguage

/// Cuts an answer that is still arriving into sentences to be read aloud. Each part is given out once, in order.
struct ScreenGuideSentenceSplitter: Sendable {
    /// Given out so far, exactly as it was written.
    private var spoken = ""

    /// `text` is the whole answer so far. The last sentence is held back until it is certain that it has ended.
    mutating func sentences(in text: String) -> [String] {
        guard let rest = rest(of: text) else { return [] }
        var parts = Self.split(rest)
        // "Version 3." can go on as "3.5". Chinese and Japanese full stops cannot.
        if let last = parts.last, !Self.hasEnded(last) { parts.removeLast() }
        return take(parts)
    }

    /// The remainder of the finished answer, or nothing when it differs from what was already read.
    mutating func finish(_ text: String) -> [String] {
        guard let rest = rest(of: text) else { return [] }
        return take(Self.split(rest))
    }

    private func rest(of text: String) -> String? {
        guard text.unicodeScalars.starts(with: spoken.unicodeScalars) else { return nil }
        return String(text.unicodeScalars.dropFirst(spoken.unicodeScalars.count))
    }

    private mutating func take(_ parts: [String]) -> [String] {
        spoken.unicodeScalars.append(contentsOf: parts.joined().unicodeScalars)
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            // A bullet or a line of dashes is not worth a pause.
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
    }

    private static func split(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var parts: [String] = []
        var start = text.startIndex
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            parts.append(String(text[start..<range.upperBound]))
            start = range.upperBound
            return true
        }
        if start < text.endIndex { parts.append(String(text[start...])) }
        return parts
    }

    private static func hasEnded(_ sentence: String) -> Bool {
        if sentence.last?.isNewline == true { return true }
        let closers: Set<Character> = ["」", "』", "”", "）", " "]
        return sentence.last { !closers.contains($0) }.map { ["。", "！", "？"].contains($0) } ?? false
    }
}
