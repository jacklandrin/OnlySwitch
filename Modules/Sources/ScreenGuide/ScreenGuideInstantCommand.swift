import Foundation

/// A question that is nothing but a simple command, which needs no model. Pure, and strict: the whole question must be
/// the command, because nobody else looks at it. Whatever is not certain is a question.
enum ScreenGuideInstantCommand: Equatable, Sendable {
    case open(String), quit(String), scroll(up: Bool)

    private static let nameLimit = 60

    /// The name comes back as it was written.
    static func match(_ question: String) -> Self? {
        guard question.utf8.count <= 1000 else { return nil }
        let original = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.contains(where: \.isNewline) else { return nil }
        let text = Folded(original)
        var range = 0..<text.characters.count
        guard !text.characters.contains("?") else { return nil }
        if let last = text.characters.last, ".。!~".contains(last) { range = 0..<(range.upperBound - 1) }
        range = text.trimmed(range)

        let bare = withoutPolite(Array(text.characters[range]))
        for words in tables {
            if words.down.contains(bare) { return .scroll(up: false) }
            if words.up.contains(bare) { return .scroll(up: true) }
        }
        range = text.stripped(range, of: polite)

        var found: [(isOpen: Bool, name: Range<Int>, length: Int, never: [[Character]])] = []
        for words in tables {
            for (isOpen, patterns) in [(true, words.open), (false, words.quit)] {
                for pattern in patterns {
                    guard let name = text.name(in: range, between: pattern) else { continue }
                    found.append((isOpen, name, pattern.before.count + pattern.after.count, words.never))
                }
            }
        }
        // The most special pattern tells where the name is. Languages that share it all have a say in what a name is.
        guard let length = found.map(\.length).max() else { return nil }
        let best = found.filter { $0.length == length }
        let said = text.stripped(best[0].name, of: polite.filter { !hasNoSpaces($0) })
        let folded = Array(text.characters[said])
        guard !said.isEmpty, isName(folded), !best.contains(where: { contains(folded, anyOf: $0.never) }) else { return nil }
        let name = String(original[text.origins[said.lowerBound]...text.origins[said.upperBound - 1]])
        guard name.count <= nameLimit else { return nil }
        return best[0].isOpen ? .open(name) : .quit(name)
    }

    /// Whether a message during a run is nothing but a word for stopping, with polite words at most.
    static func isStop(_ message: String) -> Bool {
        let said = Folded(message).characters
        let words = withoutPolite(Array(String(said).trimmingCharacters(in: punctuation)))
        return stopWords.contains(String(words).trimmingCharacters(in: punctuation))
    }

    /// Whether something said while a step is shown is nothing but a yes to it, such as "Yes, confirm". `isDone`: the user has
    /// done the step by themselves and says so. A question is no yes.
    static func isConfirmation(_ message: String, in locale: String, isDone: Bool = false) -> Bool {
        guard message.utf8.count <= 200 else { return false }
        let said = String(Folded(message).characters)
        guard !said.contains("?") else { return false }
        let parts = said.components(separatedBy: punctuation.subtracting(.whitespaces)).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !withoutPolite(Array($0)).isEmpty }
        let words = ScreenGuideConfirmWords.spoken(in: locale).flatMap { $0.yes + $0.goOn + (isDone ? $0.done : []) }
        let known = Set(words.map { String(Folded($0).characters) })
        return (1...3).contains(parts.count) && parts.allSatisfy { known.contains($0) || known.contains(String(withoutPolite(Array($0)))) }
    }

    /// Folded, without polite words and without punctuation at the ends.
    static func bare(_ message: String) -> String {
        let marks = punctuation.union(CharacterSet(charactersIn: "~"))
        let said = String(Folded(message).characters).trimmingCharacters(in: marks)
        return String(withoutPolite(Array(said))).trimmingCharacters(in: marks)
    }

    static func isQuestion(_ message: String) -> Bool { Folded(message).characters.contains("?") }

    private static let punctuation = CharacterSet(charactersIn: " .!?,、。…")
    private static let stopWords = Set(ScreenGuideInstantWords.all.flatMap(\.stop).map { String(Folded($0).characters) })

    // MARK: - The words, folded once

    private struct Pattern: Sendable {
        var before: [Character]
        var after: [Character]
        /// A space beside `{}`: the verb is a word of its own.
        var spaceBefore: Bool
        var spaceAfter: Bool

        init(_ text: String) {
            let parts = text.components(separatedBy: "{}")
            spaceBefore = parts[0].hasSuffix(" ")
            spaceAfter = parts[1].hasPrefix(" ")
            before = Folded(parts[0].trimmingCharacters(in: .whitespaces)).characters
            after = Folded(parts[1].trimmingCharacters(in: .whitespaces)).characters
        }
    }

    private struct Table: Sendable {
        var open: [Pattern], quit: [Pattern]
        var down: [[Character]], up: [[Character]], never: [[Character]]
    }

    private static let tables: [Table] = ScreenGuideInstantWords.all.map { words in
        let folded = { (list: [String]) in list.map { Folded($0).characters } }
        return Table(
            open: words.open.map(Pattern.init), quit: words.quit.map(Pattern.init),
            down: folded(words.down), up: folded(words.up), never: folded(words.never)
        )
    }
    /// Longest first, so that "molim te" is not left as "te".
    private static let polite = ScreenGuideInstantWords.all.flatMap(\.polite).map { Folded($0).characters }
        .sorted { $0.count > $1.count }
    /// Alone, these are no app's name.
    private static let notNames: Set<String> = ["o", "a", "ang", "the", "app", "it"]

    /// The text as it is compared: without case, accents and width, with one space wherever there is room. Each
    /// character remembers where it came from.
    private struct Folded {
        var characters: [Character] = []
        var origins: [String.Index] = []

        init(_ text: String) {
            for index in text.indices {
                let character = text[index]
                if character.isWhitespace {
                    if characters.last != " " { characters.append(" "); origins.append(index) }
                    continue
                }
                for folded in String(character).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) {
                    characters.append("’‘ʼ".contains(folded) ? "'" : folded)
                    origins.append(index)
                }
            }
        }

        func trimmed(_ range: Range<Int>, commas: Bool = false) -> Range<Int> {
            var range = range
            let skips = { (character: Character) in character == " " || commas && ",、".contains(character) }
            while !range.isEmpty, skips(characters[range.lowerBound]) { range = (range.lowerBound + 1)..<range.upperBound }
            while !range.isEmpty, skips(characters[range.upperBound - 1]) { range = range.lowerBound..<(range.upperBound - 1) }
            return range
        }

        /// Without polite words at either end. Commas go only with them.
        func stripped(_ range: Range<Int>, of words: [[Character]]) -> Range<Int> {
            var range = range
            while let word = words.first(where: { word in
                characters[range].starts(with: word) && isEdge(range.lowerBound + word.count, in: range, word)
            }) {
                range = trimmed((range.lowerBound + word.count)..<range.upperBound, commas: true)
            }
            while let word = words.first(where: { word in
                characters[range].reversed().starts(with: word.reversed()) && isEdge(range.upperBound - word.count, in: range, word)
            }) {
                range = trimmed(range.lowerBound..<(range.upperBound - word.count), commas: true)
            }
            return range
        }

        private func isEdge(_ position: Int, in range: Range<Int>, _ word: [Character]) -> Bool {
            if ScreenGuideInstantCommand.hasNoSpaces(word) || position <= range.lowerBound || position >= range.upperBound {
                return true
            }
            return [characters[position - 1], characters[position]].contains { $0 == " " || $0 == "," }
        }

        func name(in range: Range<Int>, between pattern: Pattern) -> Range<Int>? {
            let part = characters[range]
            guard part.count > pattern.before.count + pattern.after.count, part.starts(with: pattern.before),
                  part.reversed().starts(with: pattern.after.reversed()) else { return nil }
            let inner = (range.lowerBound + pattern.before.count)..<(range.upperBound - pattern.after.count)
            guard !pattern.spaceBefore || characters[inner.lowerBound] == " ",
                  !pattern.spaceAfter || characters[inner.upperBound - 1] == " " else { return nil }
            let name = trimmed(inner)
            return name.isEmpty ? nil : name
        }
    }

    // MARK: - Judging

    private static func hasNoSpaces(_ word: [Character]) -> Bool { word.first.map(ScreenGuideAppText.hasNoSpaces) ?? false }

    /// For the scroll phrases, which must be all that is left, polite words may stand anywhere.
    private static func withoutPolite(_ characters: [Character]) -> [Character] {
        var text = " " + String(characters) + " "
        for word in polite {
            let said = String(word)
            if hasNoSpaces(word) {
                text = text.replacingOccurrences(of: said, with: "")
            } else {
                for (before, after) in [(" ", " "), (" ", ", "), (", ", " ")] {
                    text = text.replacingOccurrences(of: before + said + after, with: " ")
                }
            }
        }
        return Array(text.trimmingCharacters(in: CharacterSet(charactersIn: " ,、")))
    }

    /// Starts like a name and is not a sentence. A dot only counts inside a word, as in "Draw.io".
    private static func isName(_ name: [Character]) -> Bool {
        guard let first = name.first, first.isLetter || first.isNumber, !notNames.contains(String(name)) else { return false }
        return name.indices.allSatisfy { index in
            guard name[index] == "." else { return !",;!?、。…".contains(name[index]) }
            return index + 1 < name.count && (name[index - 1].isLetter || name[index - 1].isNumber)
                && (name[index + 1].isLetter || name[index + 1].isNumber)
        }
    }

    private static func contains(_ name: [Character], anyOf never: [[Character]]) -> Bool {
        let text = String(name)
        let words = Set(name.split(separator: " ").map(Array.init))
        return never.contains { hasNoSpaces($0) ? text.contains(String($0)) : words.contains($0) }
    }
}
