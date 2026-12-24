import Foundation
import Testing
@testable import ScreenGuide

/// Made-up apps, so no test needs or touches a real one.
enum AppFixture {
    static func app(_ id: String, _ names: String..., pid: Int32? = nil, canQuit: Bool = true) -> ScreenGuideApp {
        ScreenGuideApp(
            bundleID: id, url: URL(fileURLWithPath: "/Fake/\(id).app"), title: names[0], names: names,
            process: pid.map { ScreenGuideAppProcess(pid: $0, launchDate: Date(timeIntervalSince1970: 1)) }, canQuit: canQuit
        )
    }

    static let wechat = app("wechat", "WeChat", "微信", pid: 1)
    static let workWechat = app("wework", "企业微信", "WeCom")
    static let safari = app("safari", "Safari", "Safari浏览器", pid: 2)
    static let music = app("music", "Music", "音乐", "音樂", "ミュージック", pid: 3)
    static let amazonMusic = app("amazon", "Amazon Music")
    static let chrome = app("chrome", "Google Chrome", "Chrome", pid: 4)
    static let canary = app("canary", "Google Chrome Canary")
    static let word = app("word", "Microsoft Word", pid: 5)
    static let wordPress = app("wordpress", "WordPress")
    static let code = app("code", "Visual Studio Code", "Code")
    static let xcode = app("xcode", "Xcode")
    static let settings = app("settings", "System Settings", "系统设置", "Systemeinstellungen")
    static let terminal = app("terminal", "Terminal", "终端", pid: 6)
    static let finder = app("finder", "Finder", "访达", pid: 7, canQuit: false)
    static let qq = app("qq", "QQ")
    static let qqMusic = app("qqmusic", "QQ音乐", "QQMusic")
    static let x = app("x", "X")
    static let textEdit = app("textedit", "TextEdit", "文本编辑")
    static let photoshop25 = app("ps25", "Adobe Photoshop 2025")
    static let photoshop26 = app("ps26", "Adobe Photoshop 2026")
    static let cafe = app("cafe", "Café Müller")
    static let appStore = app("appstore", "App Store")
    static let androidStudio = app("android", "Android Studio")
    static let all = [
        wechat, workWechat, safari, music, amazonMusic, chrome, canary, word, wordPress, code, xcode, settings, terminal, finder,
        qq, qqMusic, x, textEdit, photoshop25, photoshop26, cafe, appStore, androidStudio,
    ]
}

struct ScreenGuideAppResolverTests {
    private func found(_ question: String, _ name: String, without missing: [String] = []) -> [String] {
        ScreenGuideAppResolver.matches(question: question, name: name, among: AppFixture.all.filter { !missing.contains($0.id) }).map(\.id)
    }

    @Test(arguments: [
        ("打开微信", "微信", "wechat"), ("打开 微信 。", "微信", "wechat"), ("打开WeChat", "WeChat", "wechat"),
        ("帮我打开一下微信好吗", "微信", "wechat"), ("Open wechat", "微信", "wechat"), ("打開企業微信", "企業微信", "wework"),
        ("switch to Safari", "Safari", "safari"), ("切换到Safari吧", "Safari", "safari"), ("打开safari浏览器", "Safari浏览器", "safari"),
        ("Open ＳＡＦＡＲＩ!", "safari", "safari"), ("Safariを開いて", "Safari", "safari"), ("quit Safari's window app", "Safari", "safari"),
        ("退出音乐", "音乐", "music"), ("退出音樂", "Music", "music"), ("ミュージックを終了して", "ミュージック", "music"),
        ("open Music", "Music", "music"), ("open amazon music", "Amazon Music", "amazon"), ("open Amazon Music", "Music", "amazon"),
        ("open Chrome", "Chrome", "chrome"), ("open chrome please", "Google Chrome", "chrome"), ("open the Chrome app", "the Chrome app", "chrome"),
        ("Open Google Chrome Canary", "Google Chrome Canary", "canary"), ("Open Google Chrome Canary", "Google Chrome", "canary"),
        ("Word öffnen", "Word", "word"), ("quit Microsoft Word", "Word", "word"), ("open WordPress", "WordPress", "wordpress"),
        ("open word press", "WordPress", "wordpress"), ("open text edit", "Text Edit", "textedit"), ("open textedit", "TextEdit", "textedit"),
        ("open Code", "Code", "code"), ("open Xcode", "Xcode", "xcode"), ("open visual studio code", "VS Code", ""),
        ("open Settings", "Settings", "settings"), ("打开设置", "设置", "settings"), ("打开系统设置", "系统设置", "settings"),
        ("打开QQ音乐", "QQ音乐", "qqmusic"), ("打开 QQ 音乐", "QQ 音乐", "qqmusic"), ("打开QQ", "QQ", "qq"),
        ("open X", "X", "x"), ("open cafe muller", "Cafe Muller", "cafe"), ("open CAFE\u{0301} MÜLLER", "Café Müller", "cafe"),
        ("打开微\u{200B}信", "微信", "wechat"), ("open Sa\u{00AD}fari", "Safari", "safari"),
        ("switch from Word to Safari", "Safari", "safari"), ("open the App Store", "App Store", "appstore"),
        ("open android", "Android", "android"),
    ])
    func oneApp(question: String, name: String, expected: String) {
        #expect(found(question, name) == (expected.isEmpty ? [] : [expected]))
    }

    /// The model names an app that the question does not, whatever made it do that.
    @Test(arguments: [
        ("What does this say?", "Terminal"), ("打开微信", "终端"), ("打开微信", "企业微信"), ("open Safari", "Terminal"), ("close it", "Safari"),
        ("quit this app", "Word"), ("open the app", "App"), ("open Google", "Google"), ("open Microsoft", "Microsoft"),
        ("open 2025", "2025"), ("open Studio", "Studio"), ("打开浏览器", "浏览器"), ("open the store", "Store"), ("", "Safari"), ("open Safari", ""),
        ("open Safari", " \u{200B} "), ("open", "X"), ("fix my text", "X"), ("open passwords", "Word"), ("open words", "Word"),
        ("Tell me about Musicals", "Music"), ("open Decode", "Code"), ("打开QQ邮箱", "QQ邮箱"), ("open chromecast", "Chrome"),
        ("open Safari", "Safari; Terminal"), ("open Safari", "Saf"),
    ])
    func noApp(question: String, name: String) { #expect(found(question, name) == []) }

    @Test func longerNamesThatAreNotInstalledDoNotBecomeShorterOnes() {
        #expect(found("open Amazon Music", "Amazon Music", without: ["amazon"]) == [])
        #expect(found("打开企业微信", "企业微信", without: ["wework"]) == [])
        #expect(found("打开微信读书", "微信读书") == [])
        #expect(found("open WordPress", "WordPress", without: ["wordpress"]) == [])
        #expect(found("open Xcode", "Xcode", without: ["xcode"]) == [])
        // The model shortens the name, and the longer one is installed.
        #expect(found("打开企业微信", "微信") == [])
    }

    @Test func severalEquallyGoodAppsAreAllReturnedInOrder() {
        #expect(found("open Photoshop", "Photoshop") == ["ps25", "ps26"])
        #expect(found("open Adobe Photoshop 2026", "Adobe Photoshop 2026") == ["ps26"])
        let many = (1...9).reversed().map { AppFixture.app("p\($0)", "Painter Plus \($0)") }
        let matches = ScreenGuideAppResolver.matches(question: "open Painter", name: "Painter", among: many)
        #expect(matches.map(\.id) == (1...9).map { "p\($0)" })
    }

    /// The question says only "Chrome", so a more special app must not be opened without asking.
    @Test func aMoreSpecialAppThanTheQuestionNamesIsAChoice() {
        #expect(found("open Chrome", "Google Chrome Canary") == ["chrome", "canary"])
        #expect(found("open Chrome", "Google Chrome Canary", without: ["chrome"]) == ["canary"])
    }

    @Test func aFullNameBeatsAPart() {
        let apps = [AppFixture.app("a", "Notes Exporter"), AppFixture.app("b", "Notes"), AppFixture.app("c", "Sticky Notes")]
        #expect(ScreenGuideAppResolver.matches(question: "open notes", name: "Notes", among: apps).map(\.id) == ["b"])
    }

    @Test func aVeryLongQuestionIsHandledQuickly() {
        let question = String(repeating: "word ", count: 20000) + "Safari"
        _ = found(question, "Safari")
    }

    @Test func whatHappensNextDependsOnTheRequest() {
        typealias Feature = ScreenGuideAppFeature
        func stage(_ operation: ScreenGuideAppRequest.Operation, _ name: String) -> Feature.Stage {
            Feature.stage(for: .init(operation: operation, name: name), question: "please \(name)", among: AppFixture.all)
        }
        #expect(stage(.open, "WeChat") == .matched([AppFixture.wechat]))
        #expect(stage(.open, "Finder") == .matched([AppFixture.finder]))
        #expect(stage(.open, "Nothing") == .finished(.init(.notFound)))
        #expect(stage(.quit, "WeChat") == .matched([AppFixture.wechat]))
        #expect(stage(.quit, "Finder") == .finished(.init(.cannotQuit, title: "Finder")))
        #expect(stage(.quit, "Xcode") == .finished(.init(.notRunning, title: "Xcode")))
        #expect(stage(.quit, "Photoshop") == .finished(.init(.noneRunning)))
        #expect(stage(.quit, "Nothing") == .finished(.init(.notFound)))
        // Not open, although another app with a similar name is.
        let apps = [AppFixture.app("m", "Music"), AppFixture.app("a", "Amazon Music", pid: 9)]
        #expect(Feature.stage(for: .init(operation: .quit, name: "Music"), question: "quit Music", among: apps)
            == .finished(.init(.notRunning, title: "Music")))
        let painters = (1...9).map { AppFixture.app("p\($0)", "Painter Plus \($0)", pid: $0 > 7 ? $0 : nil) }
        #expect(Feature.stage(for: .init(operation: .quit, name: "Painter"), question: "quit Painter", among: painters)
            == .matched(Array(painters.suffix(2))))
        #expect(Feature.stage(for: .init(operation: .open, name: "Painter"), question: "open Painter", among: painters)
            == .matched(Array(painters.prefix(5))))
    }
}
