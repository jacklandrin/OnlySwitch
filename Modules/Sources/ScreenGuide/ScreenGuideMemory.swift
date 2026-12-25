import Foundation

/// Something the user asked to have remembered, in their own words. One Markdown file each, which the user may edit.
public struct ScreenGuideMemory: Equatable, Identifiable, Sendable {
    /// The file's name. Empty before it is saved.
    public var id: String
    public var text: String
    /// Only in files the user edits: the app's name.
    public var app: String?
    /// Goes only to models that run on this Mac.
    public var isLocalOnly: Bool
    /// Lines of the header that mean nothing here. They are kept.
    var otherLines: [String] = []

    public init(id: String = "", text: String, app: String? = nil, isLocalOnly: Bool = false) {
        self.id = id; self.text = text; self.app = app; self.isLocalOnly = isLocalOnly
    }

    public static let textLimit = 500
    public static let maximumCount = 200

    // MARK: The file

    /// Nil when there is nothing in it.
    public init?(id: String, file: String) {
        let blank = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        let start = file.unicodeScalars.firstIndex { !blank.contains($0) } ?? file.endIndex
        let lines = String(file[start...]).replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var body = lines[...]
        self.init(id: id, text: "")
        var topic = ""
        if lines[0].trimmingCharacters(in: .whitespaces) == "---",
           let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            for line in lines[1..<end] {
                let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'")) }
                switch (parts.first?.lowercased(), parts.count) {
                case ("app", 2): app = parts[1].isEmpty ? nil : parts[1]
                case ("local_only", _), ("local-only", _): isLocalOnly = Self.isLocalOnly(parts.count == 2 ? parts[1] : "")
                default:
                    if parts.first?.lowercased() == "topic", parts.count == 2 { topic = parts[1] }
                    otherLines.append(line)
                }
            }
            body = lines[(end + 1)...]
        } else if lines.contains(where: { $0.lowercased().hasPrefix("local_only") }) {
            // A header that is not one. What was meant to stay here stays.
            isLocalOnly = true
        }
        text = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { text = topic }
        guard !text.isEmpty else { return nil }
    }

    /// Anything but a clear no keeps it on this Mac, because a typing mistake must not send it away.
    private static func isLocalOnly(_ value: String) -> Bool {
        let value = value.split(separator: "#", omittingEmptySubsequences: false)[0].trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'"))
        return !["false", "no", "off", "0"].contains(value.lowercased())
    }

    public var file: String {
        var header = otherLines
        if let app { header.append("app: \(ScreenGuideVisibleText.line(app))") }
        header.append("local_only: \(isLocalOnly)")
        return (["---"] + header + ["---", text, ""]).joined(separator: "\n")
    }

    // MARK: What may be saved

    public enum Problem: String, Equatable, Sendable, CaseIterable { case secret, tooLong, tooMany, turnedOff, notWritten, notDeleted }

    /// Why this cannot be saved. `count` is how many others there are.
    public static func problem(with text: String, count: Int) -> Problem? {
        if isSecret(text) { return .secret }
        if text.unicodeScalars.count > textLimit { return .tooLong }
        return count >= maximumCount ? .tooMany : nil
    }

    /// The files are plain text and go to the model, so neither a password nor the number of a card belongs in one.
    static func isSecret(_ text: String) -> Bool {
        if ScreenGuideRiskWords.Risk.password.matches(text) { return true }
        if text.contains(/(?i)\bpin\b\D{0,12}\d{4}/) { return true }
        // Digits in groups, as on a card. A date or a check number may follow, so every row of whole groups counts.
        return text.matches(of: /\d+(?:[ \-.\u{A0}]{1,2}\d+)*/).contains { match in
            let groups = match.output.split { !$0.isNumber }.map { $0.compactMap(\.wholeNumberValue) }
            return groups.indices.contains { first in
                var digits: [Int] = []
                return groups[first...].contains { group in
                    digits += group
                    return (13...19).contains(digits.count) && (2...6).contains(digits[0]) && isCardNumber(digits)
                }
            }
        }
    }

    private static func isCardNumber(_ digits: [Int]) -> Bool {
        digits.reversed().enumerated().reduce(0) { sum, item in
            guard item.offset % 2 == 1 else { return sum + item.element }
            return sum + (item.element * 2 > 9 ? item.element * 2 - 9 : item.element * 2)
        } % 10 == 0
    }

    // MARK: What goes along with a question

    /// For all of them together. Some local models have little room.
    static let totalLimit = 1200

    /// Those that share words with the question first, then the newest, as many as fit.
    static func sent(_ memories: [Self], with question: String, to destination: ScreenGuideDestination) -> [Self] {
        let asked = tokens(question)
        let allowed = memories.filter { (!$0.isLocalOnly || destination.isLocal) && !isSecret([$0.text, $0.app ?? ""].joined(separator: " ")) }
        var ranked: [(index: Int, memory: Self, fit: Int)] = []
        for (index, memory) in allowed.enumerated() {
            let words = tokens([memory.text, memory.app ?? ""].joined(separator: " "))
            ranked.append((index, memory, words.intersection(asked).count))
        }
        ranked.sort { a, b in a.fit == b.fit ? a.index < b.index : a.fit > b.fit }
        var room = totalLimit
        return ranked.compactMap { item in
            var memory = item.memory
            memory.text = ScreenGuideData.limited(memory.text, to: textLimit)
            let size = memory.text.unicodeScalars.count + (memory.app?.unicodeScalars.count ?? 0)
            guard size <= room else { return nil }
            room -= size
            return memory
        }
    }

    /// Words, and pairs of characters where words are not divided.
    private static func tokens(_ text: String) -> Set<String> {
        let text = ScreenGuideAppText(text)
        return Set(text.words.flatMap { range -> [String] in
            let word = Array(text[range].string)
            guard word.contains(where: ScreenGuideAppText.hasNoSpaces) else { return word.count > 2 ? [String(word)] : [] }
            return zip(word, word.dropFirst()).map { String([$0, $1]) }
        })
    }

    private struct Line: Encodable { var id: Int, text: String, app: String? }

    /// The section for a prompt. Nil without any.
    static func section(_ memories: [Self]) -> String? {
        guard !memories.isEmpty else { return nil }
        let lines = memories.enumerated().map {
            ScreenGuideData.json(Line(id: $0.offset + 1, text: $0.element.text, app: $0.element.app.map { ScreenGuideData.limited($0, to: 80) }))
        }
        return "<memory>\n\(lines.joined(separator: "\n"))\n</memory>"
    }

    /// The user's words that may name an app to open.
    static func words(of memories: [Self]) -> String { memories.map { [$0.app, $0.text].compactMap(\.self).joined(separator: " ") }.joined(separator: "\n") }
}

/// What the question's model understood about memories.
public struct ScreenGuideMemoryRequest: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable { case save, list, forget }
    public var kind: Kind
    /// Numbers from the prompt, for `forget`.
    public var ids: [Int] = []
}
