import Foundation

/// Finds the app a question names. Works on this Mac only; the model never learns which apps there are.
///
/// An app counts only if the user's own question names it and the model means it. Text on the screen, in the reply or in
/// earlier turns can therefore never choose one. Loosening this is a security decision.
public enum ScreenGuideAppResolver {
    /// As many as fit on the panel.
    static let limit = 5
    private static let questionLimit = 2000

    /// None, one, or several equally good apps, sorted by title.
    static func matches(question: String, name: String, among candidates: [ScreenGuideApp]) -> [ScreenGuideApp] {
        let question = ScreenGuideAppText(String(question.prefix(questionLimit)))
        let wanted = phrases(name)
        guard !question.isEmpty, !wanted.isEmpty else { return [] }

        let names = candidates.map { ScreenGuideAppNames($0.names) }
        let full = names.map { $0.full.flatMap(question.occurrences) }
        /// Where the question names an app, and how well. "Music" in "Amazon Music" is not Music, if both are installed.
        func named(_ index: Int) -> [(range: Range<Int>, fit: ScreenGuideAppNames.Fit)] {
            names[index].fits.flatMap { text, fit in
                question.occurrences(of: text).filter { range in
                    !full.indices.contains { other in
                        other != index && full[other].contains { $0.count > range.count && $0.contains(range) }
                    }
                }.map { ($0, fit) }
            }
        }

        let found = candidates.indices.compactMap { index -> (index: Int, fit: ScreenGuideAppNames.Fit, ranges: [Range<Int>])? in
            guard let meant = wanted.compactMap({ names[index].fits[$0] }).min() else { return nil }
            let places = named(index)
            guard let said = places.map(\.fit).min() else { return nil }
            return (index, max(meant, said), places.filter { $0.fit == said }.map(\.range))
        }
        guard let best = found.map(\.fit).min() else { return [] }
        let chosen = found.filter { $0.fit == best }
        let ranges = Set(chosen.flatMap(\.ranges))
        // The model may complete "Chrome" to a more special app. If the same words fit another app better, the user decides.
        let better = candidates.indices.filter { index in
            !chosen.contains { $0.index == index } && named(index).contains { $0.fit < best && ranges.contains($0.range) }
        }
        return (chosen.map(\.index) + better).map { candidates[$0] }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.bundleID < $1.bundleID : order == .orderedAscending
        }
    }

    /// For a command nobody else has looked at: the whole name is one of the app's names, in full or without its maker,
    /// and exactly one app is meant. Words such as "app" around it are allowed.
    static func exact(name: String, among candidates: [ScreenGuideApp]) -> ScreenGuideApp? {
        let names = candidates.map { ScreenGuideAppNames($0.names) }
        // The longest reading that names anything decides: "the App Store" is not an app called "Store".
        for wanted in readings(name) {
            let found = names.indices.compactMap { index in
                names[index].fits[wanted].flatMap { $0 == .part ? nil : (index: index, fit: $0) }
            }
            guard let best = found.map(\.fit).min() else { continue }
            let chosen = found.filter { $0.fit == best }
            return chosen.count == 1 ? candidates[chosen[0].index] : nil
        }
        return nil
    }

    /// For the name a model chose during a run: as strict as `exact`. Copies of one app, which share their identifier, are
    /// one app, and the running one is taken.
    static func chosen(name: String, among candidates: [ScreenGuideApp]) -> ScreenGuideApp? {
        let names = candidates.map { ScreenGuideAppNames($0.names) }
        for wanted in readings(name) {
            let found = names.indices.compactMap { index in
                names[index].fits[wanted].flatMap { $0 == .part ? nil : (index: index, fit: $0) }
            }
            guard let best = found.map(\.fit).min() else { continue }
            let chosen = found.filter { $0.fit == best }.map { candidates[$0.index] }
            guard Set(chosen.map(\.bundleID)).count == 1 else { return nil }
            return chosen.first { $0.process != nil } ?? chosen.first
        }
        return nil
    }

    /// The name, and what is left without some of the fillers at its ends, longest first.
    static func readings(_ name: String) -> [ScreenGuideAppText] {
        let text = ScreenGuideAppText(name)
        let words = text.words.prefix(8)
        guard !text.isEmpty, text.words.count <= 8 else { return [] }
        let isFiller = { (word: Range<Int>) in ScreenGuideAppNames.fillers.contains(text[word].string) }
        let leading = words.prefix(while: isFiller).count, trailing = words.reversed().prefix(while: isFiller).count
        return (0...leading).flatMap { first in
            (0...trailing).compactMap { dropped -> ScreenGuideAppText? in
                let last = words.count - 1 - dropped
                return first <= last ? text[words[first].lowerBound..<words[last].upperBound] : nil
            }
        }.sorted { $0.characters.count > $1.characters.count }
    }

    /// The name as given, and without words such as "app" around it. A maker is never left out: "Amazon Music" is not Music.
    private static func phrases(_ name: String) -> [ScreenGuideAppText] {
        let text = ScreenGuideAppText(name)
        var words = text.words[...]
        while let first = words.first, ScreenGuideAppNames.fillers.contains(text[first].string) { words.removeFirst() }
        while let last = words.last, ScreenGuideAppNames.fillers.contains(text[last].string) { words.removeLast() }
        guard let first = words.first, let last = words.last else { return [] }
        return [text, text[first.lowerBound..<last.upperBound]]
    }
}
