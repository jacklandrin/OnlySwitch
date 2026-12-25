import Foundation

/// "Remember …" as the whole question, found without a model. What is saved is the rest of it, exactly as it was said.
enum ScreenGuideMemoryWords {
    /// Longest first within a language. A space at the end means that the word has to end there.
    private static let before = [
        "zapamatuj si, že ", "zapamatuj si že ", "zapamatuj si ", "merk dir, dass ", "merk dir dass ", "merke dir, dass ", "merke dir dass ", "merk dir ", "merke dir ",
        "remember that ", "remember this: ", "remember: ", "remember, ", "remember ", "keep in mind that ",
        "recuerda que ", "recuerda: ", "tandaan mo na ", "tandaan na ", "tandaan mong ", "tandaan ",
        "retiens que ", "retenez que ", "souviens-toi que ", "souvenez-vous que ", "retiens ", "retenez ",
        "zapamti da ", "zapamti ", "ricorda che ", "ricordati che ", "ricorda: ", "覚えておいて ", "覚えて ", "기억해 줘 ", "기억해줘 ",
        "onthoud dat ", "onthoud ", "zapamiętaj, że ", "zapamiętaj że ", "zapamiętaj ",
        "lembre-se de que ", "lembre-se que ", "lembre que ", "запомни, что ", "запомни что ", "запомни ",
        "zapamätaj si, že ", "zapamätaj si že ", "zapamätaj si ", "xusuusnow in ", "xusuusnow ", "unutma: ", "unutma, ", "unutma ",
        "запам'ятай, що ", "запам'ятай що ", "запам'ятай ", "记住", "記住",
    ]
    private static let after = [
        "ことを覚えておいて", "ことを覚えて", "と覚えておいて", "と覚えて", "って覚えておいて", "って覚えて", "を覚えておいて", "を覚えて",
        "라고 기억해 줘", "라고 기억해줘", "기억해 주세요", "기억해 줘", "기억해줘", " bunu hatırla", " bunu unutma", " aklında tut", " unutma",
    ]
    private static let polite = ["please ", "bitte ", "por favor ", "per favore ", "prosím ", "proszę ", "пожалуйста ", "будь ласка ", "请", "請", "帮我", "幫我", "麻烦", "麻煩", "你要", "你"]
    private static let politeAfter = ["ください", "下さい", "ね"]
    /// "Remember to …" asks for something to be done, and "what do you remember" for the list.
    private static let never = ["to ", "me ", "when ", "how ", "what ", "where ", "who ", "why ", "which ", "if ", "了", "过", "過", "什么", "什麼", "哪些", "的", "多少", "几", "幾", "谁", "誰", "没", "沒"]
    /// Questions, and the Turkish "remember to …".
    private static let neverAtEnd = ["吗", "嗎", "么", "麼", "没有", "沒有", "meyi", "mayı"]
    private static let marks = CharacterSet(charactersIn: " \t\n,，:：、.。!！;；…")
    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive, .anchored]

    /// Nil when the question is something else.
    static func text(in question: String) -> String? {
        guard question.utf8.count <= 4000, !question.contains(where: { "?？".contains($0) }) else { return nil }
        var said = question.trimmingCharacters(in: marks)
        while let range = polite.lazy.compactMap({ said.range(of: $0, options: options) }).first, !range.isEmpty { said = String(said[range.upperBound...]).trimmingCharacters(in: marks) }
        var rest: Substring?
        if let found = before.lazy.compactMap({ Self.rest(of: said, after: $0) }).first {
            rest = found
        } else {
            for word in politeAfter { if said.hasSuffix(word) { said = String(said.dropLast(word.count)) } }
            if let range = after.lazy.compactMap({ said.range(of: $0, options: options.union(.backwards)) }).first { rest = said[..<range.lowerBound] }
        }
        guard let rest else { return nil }
        let text = rest.trimmingCharacters(in: marks)
        guard text.count >= 2, !neverAtEnd.contains(where: text.hasSuffix), !never.contains(where: { (text + " ").range(of: $0, options: options) != nil }) else { return nil }
        return text
    }

    private static func rest(of said: String, after word: String) -> Substring? {
        let isWhole = word.hasSuffix(" ")
        // An apostrophe is typed in either way.
        for word in Set([word, word.replacingOccurrences(of: "'", with: "’")]) {
            guard let range = said.range(of: isWhole ? String(word.dropLast()) : word, options: options) else { continue }
            let rest = said[range.upperBound...]
            if !isWhole || rest.first.map({ !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }) == true { return rest }
        }
        return nil
    }

    /// Whether it is nothing but a refusal.
    static func isNo(_ said: String) -> Bool { refusals.contains(ScreenGuideInstantCommand.bare(said)) }

    private static let refusals = Set([
        "ne", "nechci", "nein", "nicht", "nein danke", "no", "nope", "no thanks", "don't", "do not", "cancel", "never mind", "no gracias", "hindi", "huwag",
        "non", "non merci", "annule", "no grazie", "annulla", "いいえ", "いや", "やめて", "キャンセル", "아니", "아니요", "아니오", "취소", "nee", "nee dank je", "annuleer",
        "nie", "anuluj", "não", "cancela", "cancelar", "нет", "не надо", "отмена", "maya", "hayır", "iptal", "vazgeç", "ні", "не треба", "скасувати", "abbrechen", "zrušit", "zrušiť", "odustani",
        "不", "不要", "不用", "不用了", "不要了", "不行", "不是", "不对", "不對", "不记", "不記", "别记", "別記", "算了", "取消", "否",
    ].map(ScreenGuideInstantCommand.bare))
}
