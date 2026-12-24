import Foundation
import Testing
@testable import ScreenGuide

struct ScreenGuideInstantCommandTests {
    private typealias Command = ScreenGuideInstantCommand

    @Test func everySupportedLanguageHasPhrases() {
        #expect(InstantPhrases.all.map(\.language) == [
            "cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans",
            "zh-Hant",
        ])
    }

    @Test(arguments: InstantPhrases.all)
    func commandsAreRecognised(phrases: InstantPhrases) {
        for (text, command) in phrases.commands { #expect(Command.match(text) == command, "\(text)") }
    }

    @Test(arguments: InstantPhrases.all)
    func everythingElseIsAQuestion(phrases: InstantPhrases) {
        for text in phrases.none { #expect(Command.match(text) == nil, "\(text)") }
    }

    /// The same words are something else as a question, or with a second line.
    @Test(arguments: InstantPhrases.all)
    func aQuestionMarkOrAnotherLineIsNoCommand(phrases: InstantPhrases) {
        for (text, _) in phrases.commands {
            let words = text.trimmingCharacters(in: CharacterSet(charactersIn: ".。!！～"))
            for changed in ["\(words)?", "\(words)？", "\(words) ?", "\(words)?!", "\(words)\nMail", "Mail\n\(words)"] {
                #expect(Command.match(changed) == nil, "\(changed)")
            }
        }
    }

    @Test(arguments: InstantPhrases.all)
    func spacesAroundItAndOneFinalMarkDoNotMatter(phrases: InstantPhrases) {
        for (text, command) in phrases.commands {
            let words = text.trimmingCharacters(in: CharacterSet(charactersIn: ".。!！～"))
            for changed in [words, "  \(words)\n", "\(words)!", "\(words)。", "\(words)！", "\(words)～"] {
                #expect(Command.match(changed) == command, "\(changed)")
            }
        }
    }

    @Test(arguments: [
        "", " \n", "?", ".", "Safari", "open", "Open.", "please open", "quit", "Quit please", "switch to", "scroll", "up", "打开", "请打开。", "退出",
        "切换到", "滚动", "Öffne", "Safariを", "を開いて", "열어 줘", "'yi aç", "Abra o", "Buksan ang",
    ])
    func aVerbOrANameAloneIsNoCommand(text: String) { #expect(Command.match(text) == nil) }

    /// The verb is a word of its own.
    @Test(arguments: ["OpenOffice", "Openoffice Safari", "Quitter's Club", "Reopen Safari", "Furniture", "Stopwatch"])
    func aVerbInsideAnotherWordIsNoVerb(text: String) { #expect(Command.match(text) == nil) }

    @Test func theNameIsReturnedAsWritten() {
        #expect(Command.match("open OpenOffice") == .open("OpenOffice"))
        #expect(Command.match("open cAFÉ Müller") == .open("cAFÉ Müller"))
        #expect(Command.match("打开QQ音乐") == .open("QQ音乐"))
        #expect(Command.match("quit 1Password 8") == .quit("1Password 8"))
    }

    @Test(arguments: [
        "open Safari, Mail", "open Safari; Mail", "open Safari. Mail", "open Safari! Mail", "open Safari? Mail", "打开微信、备忘录", "打开微信。备忘录",
        "打开微信；备忘录", "open Safari\nMail", "open Safari\r\nMail", "open Safari\u{2028}Mail", "open\nSafari",
    ])
    func aNameHasNoSentenceMarksOrLineBreaks(text: String) { #expect(Command.match(text) == nil) }

    @Test func aNameHasAtMostSixtyCharacters() {
        let name = String(repeating: "a", count: 60)
        #expect(Command.match("open \(name)") == .open(name))
        #expect(Command.match("open \(name)a") == nil)
        #expect(Command.match("quit \(name)a") == nil)
        #expect(Command.match("open " + String(repeating: "a ", count: 50_000)) == nil)
    }
}

/// Stricter than what the model's understanding is checked with: nobody else has looked at the question.
struct ScreenGuideAppExactTests {
    private func found(_ name: String, without missing: [String] = []) -> String? {
        ScreenGuideAppResolver.exact(name: name, among: AppFixture.all.filter { !missing.contains($0.id) })?.id
    }

    @Test(arguments: [
        // Full names, in any language the app has, however they are written.
        ("Safari", "safari"), ("SAFARI", "safari"), ("ＳＡＦＡＲＩ", "safari"), ("微信", "wechat"), ("WeChat", "wechat"), ("Safari浏览器", "safari"),
        ("ミュージック", "music"), ("Systemeinstellungen", "settings"), ("cafe muller", "cafe"), ("text edit", "textedit"), ("X", "x"), ("QQ", "qq"),
        ("Google Chrome Canary", "canary"), ("Visual Studio Code", "code"), ("App Store", "appstore"),
        // Without the maker and the like.
        ("Word", "word"), ("Settings", "settings"), ("设置", "settings"), ("Photoshop 2026", "ps26"),
        // Words around it that say nothing.
        ("the Safari app", "safari"), ("my Terminal", "terminal"), ("微信 App", "wechat"), ("the App Store", "appstore"), ("the Word app", "word"),
        // Traditional characters for an app that only has a simplified name.
        ("企業微信", "wework"), ("訪達", "finder"), ("文本編輯", "textedit"),
        // The name of another app is part of it.
        ("Amazon Music", "amazon"), ("QQ音乐", "qqmusic"), ("WordPress", "wordpress"), ("Xcode", "xcode"), ("企业微信", "wework"),
    ])
    func oneApp(name: String, expected: String) { #expect(found(name) == expected) }

    @Test(arguments: [
        "", " ", "\u{200B}", "app", "the app", "应用", "Google", "Microsoft", "2026", "Nothing",
        // A part that tells it from others is enough with a model, but not here.
        "Canary", "Visual Studio", "Android", "Müller",
        // Two are equally good.
        "Photoshop", "Adobe Photoshop",
        // Anything more.
        "Safari and write", "Safari please", "Safari window", "Safari in a new window", "Safari Mail", "微信读书", "微信和音乐", "Words", "Saf",
    ])
    func noApp(name: String) { #expect(found(name) == nil) }

    @Test func aLongerNameThatIsNotInstalledDoesNotBecomeAShorterOne() {
        #expect(found("Amazon Music", without: ["amazon"]) == nil)
        #expect(found("企业微信", without: ["wework"]) == nil)
        #expect(found("QQ音乐", without: ["qqmusic"]) == nil)
        #expect(found("WordPress", without: ["wordpress"]) == nil)
    }

    @Test func aFullNameBeatsAShortOne() {
        let word = AppFixture.app("a", "Microsoft Word"), other = AppFixture.app("b", "Word")
        for apps in [[word, other], [other, word]] {
            #expect(ScreenGuideAppResolver.exact(name: "Word", among: apps) == other)
            #expect(ScreenGuideAppResolver.exact(name: "Microsoft Word", among: apps) == word)
        }
    }

    @Test func twoAppsWithTheSameNameAreNotOne() {
        let apps = [AppFixture.app("a", "Notes"), AppFixture.app("b", "Notes")]
        #expect(ScreenGuideAppResolver.exact(name: "Notes", among: apps) == nil)
        #expect(ScreenGuideAppResolver.exact(name: "Notes", among: []) == nil)
        let short = [AppFixture.app("a", "Apple Notes"), AppFixture.app("b", "Microsoft Notes")]
        #expect(ScreenGuideAppResolver.exact(name: "Notes", among: short) == nil)
    }
}
