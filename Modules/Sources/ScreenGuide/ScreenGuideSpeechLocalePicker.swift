import Foundation

public enum ScreenGuideSpeechLocalePicker {
    /// `SpeechTranscriber.supportedLocale(equivalentTo:)` picks an arbitrary region for a bare language, so the
    /// usual one is named here.
    private static let usualRegions = [
        "cs": "CZ", "de": "DE", "en": "US", "es": "ES", "fr": "FR", "hr": "HR", "it": "IT", "ja": "JP", "ko": "KR",
        "nl": "NL", "pl": "PL", "pt": "BR", "ru": "RU", "sk": "SK", "tr": "TR", "uk": "UA", "zh": "CN",
    ]

    /// Prefers `SpeechTranscriber`, then `DictationTranscriber`. Nil when neither knows the language.
    public static func pick(
        choice: String?, appLanguage: String, macRegion: String?, speech: [String], dictation: [String]
    ) -> ScreenGuideSpeechLocale? {
        let wanted = choice ?? appLanguage
        if let id = match(wanted, macRegion, speech) { return .init(identifier: id, engine: .speech) }
        if let id = match(wanted, macRegion, dictation) { return .init(identifier: id, engine: .dictation) }
        return nil
    }

    private static func match(_ wanted: String, _ macRegion: String?, _ supported: [String]) -> String? {
        let locale = Locale(identifier: wanted)
        guard let language = locale.language.languageCode?.identifier else { return nil }
        let same = supported.filter { Locale(identifier: $0).language.languageCode?.identifier == language }.sorted()
        func inRegion(_ region: String?) -> String? {
            guard let region else { return nil }
            return same.first { Locale(identifier: $0).region?.identifier == region }
        }
        if wanted.contains("Hant") { return inRegion("TW") }
        if wanted.contains("Hans") { return inRegion("CN") }
        return inRegion(locale.region?.identifier) ?? inRegion(macRegion) ?? inRegion(usualRegions[language]) ?? same.first
    }
}
