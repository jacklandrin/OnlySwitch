import Foundation

/// A text as names are compared in it: without case, accents, width, invisible characters, spaces or punctuation, and with
/// traditional Chinese characters simplified. Where the words begin is remembered.
struct ScreenGuideAppText: Hashable {
    private(set) var characters: [Character] = []
    /// Positions between two words. The start and the end always count.
    private(set) var gaps: Set<Int> = [0]

    init(_ text: String) {
        let visible = String(String.UnicodeScalarView(text.unicodeScalars.filter {
            !$0.properties.isDefaultIgnorableCodePoint && $0.properties.generalCategory != .format
        }))
        var folded = visible.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        if folded.contains(where: Self.hasNoSpaces) {
            folded = folded.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? folded
        }
        for character in folded {
            guard character.isLetter || character.isNumber else {
                gaps.insert(characters.count)
                continue
            }
            // Chinese or Japanese beside another script needs no space.
            if let last = characters.last, Self.hasNoSpaces(last) != Self.hasNoSpaces(character) { gaps.insert(characters.count) }
            characters.append(character)
        }
        gaps.insert(characters.count)
    }

    private init(_ part: ArraySlice<Character>, gaps: Set<Int>) {
        characters = Array(part)
        self.gaps = Set(gaps.filter(part.indices.contains).map { $0 - part.startIndex }).union([0, part.count])
    }

    var isEmpty: Bool { characters.isEmpty }
    var words: [Range<Int>] {
        let ends = gaps.sorted()
        return zip(ends, ends.dropFirst()).map { $0..<$1 }
    }
    subscript(range: Range<Int>) -> Self { Self(characters[range], gaps: gaps) }
    var string: String { String(characters) }

    static func == (a: Self, b: Self) -> Bool { a.characters == b.characters }
    func hash(into hasher: inout Hasher) { hasher.combine(characters) }

    /// Where `name` stands as whole words. In scripts without spaces, any place will do.
    func occurrences(of name: Self) -> [Range<Int>] {
        let count = name.characters.count
        guard count > 0, count <= characters.count else { return [] }
        return (0...(characters.count - count)).compactMap { start in
            let range = start..<(start + count)
            guard characters[start] == name.characters[0], isBoundary(range.lowerBound), isBoundary(range.upperBound),
                  characters[range].elementsEqual(name.characters) else { return nil }
            // Speech writes "text edit" for TextEdit. In a short name, that would be a coincidence.
            let isSplit = gaps.contains { $0 > range.lowerBound && $0 < range.upperBound && !name.gaps.contains($0 - start) }
            return isSplit && count < 5 ? nil : range
        }
    }

    private func isBoundary(_ position: Int) -> Bool {
        gaps.contains(position) || Self.hasNoSpaces(characters[position - 1]) && Self.hasNoSpaces(characters[position])
    }

    /// Scripts that do not separate words, and Korean, which adds endings to them.
    static func hasNoSpaces(_ character: Character) -> Bool {
        guard let value = character.unicodeScalars.first?.value else { return false }
        return switch value {
        case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1100...0x11FF, 0x1780...0x17FF, 0x3005...0x3007, 0x3040...0x30FF, 0x3130...0x318F,
             0x31F0...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0x20000...0x323AF: true
        default: false
        }
    }
}

/// What a person may call an app: one of its names, or a part of one that tells it from other apps.
struct ScreenGuideAppNames {
    /// Lower is better.
    enum Fit: Int, Comparable {
        case full
        /// Without the maker and the like: "Word" for "Microsoft Word".
        case short
        /// Any other telling part: "Photoshop" for "Photoshop Elements".
        case part

        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    private(set) var fits: [ScreenGuideAppText: Fit] = [:]
    var full: [ScreenGuideAppText] { fits.filter { $0.value == .full }.map(\.key) }

    init(_ names: [String]) {
        for name in Set(names) {
            let text = ScreenGuideAppText(String(name.prefix(ScreenGuideAppRequest.nameLimit)))
            guard !text.isEmpty else { continue }
            let words = Array(text.words.prefix(8))
            guard !words.allSatisfy({ Self.fillers.contains(text[$0].string) }) else { continue }
            add(text, .full)
            for first in words.indices {
                for last in words[first...].indices where first > 0 || last < words.count - 1 {
                    let part = text[words[first].lowerBound..<words[last].upperBound]
                    guard words[first...last].contains(where: { Self.isTelling(text[$0]) }) else { continue }
                    let rest = words[..<first] + words[(last + 1)...]
                    add(part, rest.allSatisfy { Self.isDroppable(text[$0].string) } ? .short : .part)
                }
            }
            for affix in Self.affixes {
                // These names have no space at which they could be divided.
                let characters = text.characters, affix = Array(affix)
                if characters.count >= affix.count + 2, text.words.count == 1, characters.starts(with: affix) {
                    add(text[affix.count..<characters.count], .short)
                }
            }
        }
    }

    private mutating func add(_ text: ScreenGuideAppText, _ fit: Fit) { fits[text] = min(fit, fits[text] ?? fit) }

    private static func isTelling(_ word: ScreenGuideAppText) -> Bool {
        let isLongEnough = word.characters.count >= (word.characters.contains(where: ScreenGuideAppText.hasNoSpaces) ? 2 : 3)
        return isLongEnough && !isDroppable(word.string) && !generic.contains(word.string)
    }

    private static func isDroppable(_ word: String) -> Bool {
        word.allSatisfy(\.isNumber) || fillers.contains(word) || makers.contains(word)
    }

    /// These say nothing about which app is meant, alone or around a name.
    static let fillers: Set<String> = [
        "a", "an", "and", "app", "apps", "application", "applications", "by", "desktop", "for", "in", "mac", "macos", "my", "of", "on",
        "osx", "program", "software", "system", "the", "to", "with", "应用", "应用程序", "软件", "程序", "系统",
    ]
    private static let makers: Set<String> = [
        "adobe", "alibaba", "amazon", "apple", "autodesk", "baidu", "cisco", "google", "jetbrains", "logitech", "microsoft", "mozilla",
        "nvidia", "oracle", "samsung", "sony", "tencent", "腾讯", "百度", "阿里",
    ]
    /// These tell apps of one kind apart, but do not name one.
    private static let generic: Set<String> = [
        "agent", "alpha", "assistant", "basic", "beta", "browser", "center", "centre", "classic", "client", "cloud", "community",
        "control", "dev", "developer", "edition", "editor", "element", "elements", "enterprise", "express", "file", "files", "free",
        "helper", "home", "installer", "launcher", "lite", "live", "manager", "max", "menu", "mini", "mobile", "monitor", "new", "nightly",
        "office", "one", "online", "open", "personal", "player", "plus", "preview", "pro", "professional", "quit", "reader", "remote",
        "screen", "server", "service", "setup", "standard", "store", "studio", "suite", "support", "team", "time", "tool", "tools",
        "ultimate", "ultra", "uninstaller", "update", "updater", "utilities", "utility", "version", "video", "viewer", "web", "window", "windows",
        "浏览器", "助手", "工具", "中心", "管理器", "商店", "客户端", "专业版", "播放器", "电脑版", "桌面版", "输入法", "ブラウサ",
    ]
    private static let affixes = ["系统"]
}
