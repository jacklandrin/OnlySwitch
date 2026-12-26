import Foundation
import Testing
@testable import ScreenGuide

struct ScreenGuideLocalizationTests {
    private static let languages = [
        "cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant",
    ]

    private func strings(_ catalog: String) throws -> [String: [String: Any]] {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("Localization/\(catalog).xcstrings"))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(json["strings"] as? [String: [String: Any]])
    }

    private func value(_ entry: [String: Any]?, _ language: String) -> String? {
        let localizations = entry?["localizations"] as? [String: [String: Any]]
        let unit = localizations?[language]?["stringUnit"] as? [String: String]
        return unit?["state"] == "translated" ? unit?["value"] : nil
    }

    @Test func everyKeyIsTranslated() throws {
        let strings = try strings("Localizable")
        for key in ScreenGuideStrings.keys {
            for language in Self.languages {
                let text = value(strings[key], language)
                #expect(text?.isEmpty == false, "Missing \(language): \(key)")
                if key.contains("%@") { #expect(text?.contains("%@") == true, "\(language) drops %@: \(key)") }
                if key.contains("%d") { #expect(text?.contains("%d") == true, "\(language) drops %d: \(key)") }
            }
        }
    }

    /// The panel must not name a word that then confirms nothing.
    @Test func whatTheHintSaysConfirms() throws {
        let strings = try strings("Localizable")
        for (key, isDone) in [("Screen Guide Interject Hint Confirm", false), ("Screen Guide Interject Hint Continue", true)] {
            for language in Self.languages {
                let hint = try #require(value(strings[key], language))
                let word = try #require(hint.firstMatch(of: /[“„«「](.+?)[”“»」]/)).1.trimmingCharacters(in: .whitespacesAndNewlines)
                #expect(ScreenGuideInstantCommand.isConfirmation(word, in: language, isDone: isDone), "\(language): \(word)")
            }
        }
        // People read the button aloud.
        for (key, isDone) in [("Screen Guide Plan Confirm", false), ("Screen Guide Act Continue", true)] {
            for language in Self.languages {
                let title = try #require(value(strings[key], language))
                #expect(ScreenGuideInstantCommand.isConfirmation(title, in: language, isDone: isDone), "\(language): \(title)")
            }
        }
    }

    @Test func theModelForOperatingAppsIsNamed() throws {
        let strings = try strings("Localizable")
        for key in ["Screen Guide Act Model", "Screen Guide Act Model Same", "Screen Guide Act Model Footer"] {
            #expect(ScreenGuideStrings.keys.contains(key), "Not listed: \(key)")
        }
        #expect(value(strings["Screen Guide Act Model"], "en") == "Model for Operating Apps")
        #expect(value(strings["Screen Guide Act Model Same"], "en") == "Same as Skywalk")
    }

    @Test func everyFailureHasACatalogMessage() {
        let used = ScreenGuideFailure.allCases.map(\.messageKey) + ScreenGuideVoiceFailure.allCases.map(\.messageKey)
            + ScreenGuideActionOutcome.allCases.map(\.messageKey) + ScreenGuideAppOutcome.allCases.map(\.messageKey)
        for key in used { #expect(ScreenGuideStrings.keys.contains(key)) }
    }

    @Test func theMicrophoneReasonIsTranslated() throws {
        let entry = try strings("InfoPlist")["NSMicrophoneUsageDescription"]
        #expect(value(entry, "en") == "OnlySwitch listens while you hold the Skywalk talk shortcut, or until you end Continuous Conversation. Speech is recognized on this Mac.")
        for language in Self.languages {
            #expect(value(entry, language)?.contains("Skywalk") == true, "Missing \(language) reason")
        }
    }

    @Test(arguments: [
        "Screen Guide Open Listening", "Screen Guide Open Listening Footer", "Screen Guide Open Listening Explain Title",
        "Screen Guide Open Listening Explain Message", "Screen Guide Open Listening On", "Screen Guide Open Listening Paused",
        "Screen Guide Open Listening By Hand", "Screen Guide Open Listening End",
    ])
    func theTextsOfContinuousConversationAreTranslated(key: String) throws {
        #expect(ScreenGuideStrings.keys.contains(key))
        let entry = try strings("Localizable")[key]
        for language in Self.languages { #expect(value(entry, language)?.isEmpty == false, "Missing \(language)") }
    }

    /// What the user agrees to, and what the microphone's own prompt says about it.
    @Test func theTextsSayWhatAnOpenMicrophoneMeans() throws {
        let strings = try strings("Localizable")
        func text(_ key: String) -> String { value(strings[key], "en") ?? "" }
        for part in ["other people", "picture of the front window", "to your model", "under way", "on this Mac", "held shortcut", "two quiet minutes"] {
            #expect(text("Screen Guide Open Listening Explain Message").contains(part), "\(part) is missing")
        }
        #expect(text("Screen Guide Open Listening Footer").contains("VoiceOver"))
        // The setting has one name in every language.
        let reason = try self.strings("InfoPlist")["NSMicrophoneUsageDescription"]
        for language in Self.languages {
            let name = try #require(value(strings["Screen Guide Open Listening"], language))
            #expect(value(reason, language)?.localizedCaseInsensitiveContains(name) == true, "\(language) does not name the setting")
        }
    }

    @Test(arguments: ScreenGuideOpenNotice.allCases)
    func everyNoticeOfContinuousConversationIsTranslated(notice: ScreenGuideOpenNotice) throws {
        #expect(ScreenGuideStrings.keys.contains(notice.messageKey))
        let entry = try strings("Localizable")[notice.messageKey]
        for language in Self.languages { #expect(value(entry, language)?.isEmpty == false, "Missing \(language)") }
    }

    @Test func theConsentTextNamesEverythingThatIsSent() throws {
        let text = value(try strings("Localizable")["Screen Guide Consent Message %@"], "en")
        for part in ["switches", "names of its controls", "menu commands", "contents of its text fields",
            "earlier questions and answers", "after each step", "whichever app is in front", "password manager",
            "name of the app in front", "the steps so far", "memories"] {
            #expect(text?.contains(part) == true)
        }
    }

    /// Next takes and sends a picture even if nothing has changed.
    @Test(arguments: ["Screen Guide Consent Message %@", "Screen Guide Teach Offer Note"])
    func theTextsAboutALessonNameTheNextButton(key: String) throws {
        let strings = try strings("Localizable")
        for language in Self.languages {
            let next = try #require(value(strings["Screen Guide Teach Next"], language))
            #expect(value(strings[key], language)?.contains(next) == true, "\(language) does not name Next")
        }
    }

    /// A browser's menus are never read, but what its window shows is sent like any other app's.
    @Test(arguments: ["Screen Guide Consent Message %@", "Screen Guide Act Explain Message"])
    func theTextsSayWhatAWebBrowserSends(key: String) throws {
        let text = value(try strings("Localizable")[key], "en")
        for part in ["visible text", "other controls", "web browsers", "page", "tab"] {
            #expect(text?.contains(part) == true, "\(part) is missing")
        }
    }

    /// No text may promise that every step asks while a setting can change that.
    @Test func theTextsSayWhichStepsRunByThemselves() throws {
        let strings = try strings("Localizable")
        func text(_ key: String) -> String { value(strings[key], "en") ?? "" }
        #expect(text("Screen Guide Act Footer").contains("unless you turn that off below"))
        #expect(text("Screen Guide Act Explain Message").contains("unless you turn that off"))
        for part in ["Start", "may not be undoable", "web page", "mislead", "web browsers", "web links", "main button", "no name", "VoiceOver"] {
            #expect(text("Screen Guide Act Unattended Explain Message").contains(part), "\(part) is missing")
        }
        for part in ["without asking", "web links", "main button", "no name"] {
            #expect(text("Screen Guide Act Unattended Offer Note").contains(part), "\(part) is missing")
        }
    }

    /// Opening does not ask, and one setting also lets an app quit without asking.
    @Test func theTextsSayWhenAppsOpenAndQuitWithoutAsking() throws {
        let strings = try strings("Localizable")
        func text(_ key: String) -> String { value(strings[key], "en") ?? "" }
        for part in ["Opening", "at once", "Quitting asks first", "unsaved changes", "never sent"] {
            #expect(text("Screen Guide App Control Footer").contains(part), "\(part) is missing")
        }
        for key in ["Screen Guide Act Unattended Footer", "Screen Guide Act Unattended Explain Message"] {
            #expect(text(key).contains("ask it to quit an app") && text(key).contains("VoiceOver"), "\(key)")
        }
        #expect(text("Screen Guide Act Unattended Explain Message").contains("unsaved changes"))
        // These two once promised more than is true.
        #expect(!text("Screen Guide Switch Control Footer").contains("anything"))
        #expect(!text("Screen Guide Permissions Footer").contains("only after you confirm each step"))
    }

    @Test func everyActMessageIsInTheCatalog() {
        let ends: [ScreenGuideActEnd] = [
            .done(""), .cannot(""), .stopped, .expired, .badStep, .unavailableStep, .noProgress, .stepLimit, .timeLimit,
            .modelTimedOut, .notAllowed, .windowUnavailable, .appUnavailable, .userTookOver,
        ]
        let operations: [ScreenGuideOperation] = [.press, .choose, .focus, .submit, .replaceText(""), .insertText(""), .reveal, .page(up: true),
            .openApp(""), .quitApp(""), .click(ScreenGuidePoint(x: 0, y: 0), count: 1), .click(ScreenGuidePoint(x: 0, y: 0), count: 2), .draw([]),
        ]
        let used = ends.map(\.messageKey) + operations.map(\.titleKey) + ScreenGuideActBlock.allCases.map(\.messageKey)
            + ScreenGuideHandOver.allCases.map(\.messageKey) + ScreenGuideActWarning.allCases.map(\.messageKey)
            + ScreenGuideStepOutcome.allCases.map(\.messageKey) + ScreenGuideMemory.Problem.allCases.map(\.messageKey)
        for key in used { #expect(ScreenGuideStrings.keys.contains(key), "Missing key: \(key)") }
    }

    @Test func everyTeachMessageIsInTheCatalog() {
        let ends: [ScreenGuideTeachEnd] = [.done(""), .cannot(""), .stopped, .expired, .noProgress, .stepLimit, .timeLimit, .notAllowed]
        let pauses: [ScreenGuideTeachPause] = [.secret, .deniedApp, .ownApp, .noWindow]
        for key in ends.map(\.messageKey) + pauses.map(\.messageKey) { #expect(ScreenGuideStrings.keys.contains(key), "Missing key: \(key)") }
    }

    /// Finds keys that are used in the code but were never listed, and so never checked for translations.
    @Test func everyKeyInTheSourcesIsListed() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("Sources/ScreenGuide")
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            for match in try String(contentsOf: file, encoding: .utf8).matches(of: /"(Screen Guide[^"\\]*)"/) {
                #expect(ScreenGuideStrings.keys.contains(String(match.1)), "Not listed: \(match.1)")
            }
        }
    }

    @Test func theScreenCaptureReasonCoversTheApp() throws {
        let entry = try strings("InfoPlist")["NSScreenCaptureUsageDescription"]
        #expect(value(entry, "en") == "OnlySwitch captures windows for Dock previews, menu bar icons and the questions you ask Skywalk.")
        for language in Self.languages {
            #expect(value(entry, language)?.contains("Skywalk") == true, "Outdated \(language) reason")
        }
    }
}
