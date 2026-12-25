import Foundation

/// What something said to a step that waits for the user stands for. Pure. The raw values are logged, never the words.
///
/// Speech recognition often writes down other characters with the same sound. Taken as a message, they would replace the task.
enum ScreenGuideSpokenReply: String, Equatable, Sendable {
    /// Stands for the button.
    case yes
    /// Noise, or too close to a yes to be a new request. The user is shown what was heard and says it again.
    case unclear
    /// Changes or adds to the task.
    case message

    /// `allowsMishearing`: whether characters that sound exactly like "确认" may stand for it. Never where something may be deleted.
    static func judge(_ words: String, in locale: String, isDone: Bool, allowsMishearing: Bool) -> Self {
        typealias Command = ScreenGuideInstantCommand
        if Command.isConfirmation(words, in: locale, isDone: isDone) { return .yes }
        if Command.isStop(words) { return .message }
        let said = Command.bare(words)
        // "请", or a full stop.
        guard !said.isEmpty else { return .unclear }
        let isQuestion = Command.isQuestion(words)
        if isQuestion, Command.isConfirmation(said, in: locale, isDone: isDone) { return .unclear }
        if allowsMishearing, !isQuestion, isMandarin(locale), said.allSatisfy(isHan), homophones.contains(mandarinSound(said)) { return .yes }
        if isNoise(said) { return .unclear }
        // Spanish for "no", one letter away from "de acuerdo".
        guard said != "desacuerdo" else { return .message }
        let sound = sound(said)
        let known = ScreenGuideConfirmWords.spoken(in: locale).flatMap { $0.yes + $0.goOn + (isDone ? $0.done : []) }
        return known.contains { isClose(sound, to: self.sound(Command.bare($0))) } ? .unclear : .message
    }

    /// Only the words that say nothing but yes. Everyday ones such as "好" and "是" sound like too much else.
    private static let homophones = Set(["确认", "我确认", "确认一下", "确认吧", "确认执行", "确定"].map(mandarinSound))

    private static func isMandarin(_ locale: String) -> Bool { Locale.Language(identifier: locale).languageCode?.identifier == "zh" }

    private static func isHan(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { (0x3400...0x4DBF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }

    /// A lone letter, or a sound people make while they think. Other single characters say something, such as "红" or "错".
    private static func isNoise(_ said: String) -> Bool { said.count == 1 && said.allSatisfy(\.isCased) || fillers.contains(said) }

    private static let fillers: Set<String> = [
        "嗯", "啊", "呃", "额", "額", "哦", "喔", "噢", "唉", "诶", "誒", "呢", "え", "あ", "う", "ん", "うん", "えっと", "어", "음", "아",
        "uh", "um", "er", "eh", "ah", "oh", "hm", "hmm", "mm", "mhm", "äh", "ähm", "euh", "em", "ehm", "эм", "ээ", "ну",
    ].reduce(into: []) { $0.insert(ScreenGuideInstantCommand.bare($1)) }

    /// In Latin letters, without tones and accents.
    private static func sound(_ text: String) -> [Character] {
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        return latin.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter(\.isLetter)
    }

    /// "ng" and "n" are often not told apart.
    private static func mandarinSound(_ text: String) -> String { String(sound(text)).replacingOccurrences(of: "ng", with: "n") }

    /// One letter at most: with two, "onaylamıyorum" would be close to "onaylıyorum", which it refuses, and so in other languages.
    private static func isClose(_ said: [Character], to word: [Character]) -> Bool {
        if said == word { return true }
        // In short words one other letter makes another word.
        return word.count >= 6 && abs(said.count - word.count) <= 1 && distance(said, word) <= 1
    }

    /// How many letters have to be changed, added or left out.
    private static func distance(_ left: [Character], _ right: [Character]) -> Int {
        var row = Array(0...right.count)
        for (i, a) in left.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, b) in right.enumerated() {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, diagonal + (a == b ? 0 : 1))
                diagonal = above
            }
        }
        return row[right.count]
    }
}
