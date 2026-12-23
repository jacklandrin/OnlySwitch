import Testing
@testable import ScreenGuide

struct ScreenGuideSpeechLocalePickerTests {
    private static let speech = ["de-AT", "de-CH", "de-DE", "en-AU", "en-GB", "en-US", "es-ES", "pt-BR", "pt-PT", "yue-CN", "zh-CN", "zh-HK", "zh-TW"]
    private static let dictation = ["cs-CZ", "en-US", "nl-BE", "nl-NL", "ru-RU"]

    private func pick(_ app: String, choice: String? = nil, region: String? = "DE") -> ScreenGuideSpeechLocale? {
        ScreenGuideSpeechLocalePicker.pick(
            choice: choice, appLanguage: app, macRegion: region, speech: Self.speech, dictation: Self.dictation
        )
    }

    @Test(arguments: [
        ("en", "GB", "en-GB"), ("en", "DE", "en-US"), ("de", "AT", "de-AT"), ("de", "US", "de-DE"), ("es", "MX", "es-ES"),
        ("pt-BR", "PT", "pt-BR"), ("zh-Hans", "TW", "zh-CN"), ("zh-Hant", "CN", "zh-TW"),
    ])
    func followsTheAppLanguageAndTheRegion(app: String, region: String, expected: String) {
        #expect(pick(app, region: region) == ScreenGuideSpeechLocale(identifier: expected, engine: .speech))
    }

    @Test func fallsBackToDictation() {
        #expect(pick("cs") == ScreenGuideSpeechLocale(identifier: "cs-CZ", engine: .dictation))
        #expect(pick("nl") == ScreenGuideSpeechLocale(identifier: "nl-NL", engine: .dictation))
    }

    @Test(arguments: ["fil", "so"])
    func reportsUnsupportedLanguages(app: String) { #expect(pick(app) == nil) }

    @Test func aChoiceOverridesTheAppLanguage() {
        #expect(pick("fil", choice: "en-AU")?.identifier == "en-AU")
    }
}
