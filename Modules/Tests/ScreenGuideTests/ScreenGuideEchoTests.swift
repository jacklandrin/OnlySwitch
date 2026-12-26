import Testing
@testable import ScreenGuide

struct ScreenGuideEchoTests {
    private func meter(noise: Float, echo: Float, slices: Int = 80) -> ScreenGuideEchoMeter {
        var meter = ScreenGuideEchoMeter()
        for _ in 0..<200 { meter.add(played: -120, heard: noise) }
        for _ in 0..<slices { meter.add(played: -20, heard: echo) }
        return meter
    }

    @Test func aDeviceHasToShowThatItHearsNothing() {
        #expect(!ScreenGuideEchoMeter().isClean)
        #expect(!meter(noise: -65, echo: -64, slices: 74).isClean && meter(noise: -65, echo: -64).isClean)
        #expect(!meter(noise: -65, echo: -30).isClean && !meter(noise: -80, echo: -45).isClean)
        // Loud rooms are as loud while something is played.
        #expect(meter(noise: -48, echo: -45).isClean)
    }

    @Test func oneLoudMomentDecidesNothingAndASecondTryCounts() {
        var meter = meter(noise: -65, echo: -30)
        for slice in 0..<150 { meter.add(played: -20, heard: slice % 10 == 0 ? -20 : -64) }
        #expect(meter.isClean)
        // The user begins to talk over it, which is no echo.
        for slice in 0..<75 { meter.add(played: -20, heard: slice > 45 ? -20 : -64) }
        #expect(meter.isClean)
        for _ in 0..<75 { meter.add(played: -20, heard: -30) }
        #expect(!meter.isClean)
    }

    @Test func silenceProvesNothing() {
        var meter = ScreenGuideEchoMeter()
        for _ in 0..<1000 { meter.add(played: -120, heard: -120) }
        // The microphone is switched off, or nothing arrives from it.
        for _ in 0..<1000 { meter.add(played: -20, heard: -120) }
        for _ in 0..<1000 { meter.add(played: -20, heard: nil) }
        #expect(!meter.isClean)
    }

    @Test(arguments: [
        ("click the stop button", "Then click the Stop button.", true), ("safari", "Open Safari or Mail.", true), ("stop", "Click Stop to end it.", false), ("停止", "然后点击停止按钮。", false),
        // As the system's recognizer reported a synthesized voice.
        ("Cl", "Click the Stop button in the toolbar.", true), ("Klicke auf Sto", "Klicke auf Stopp und starte neu.", true),
        ("Click the stock button in the toolbar, then choose", "Click the Stop button in the toolbar, then choose Clean.", true),
        ("click the other button", "Click the Stop button.", false), ("what is freeform", "Freeform is an app for drawing.", false), ("no open the other one", "Click the other window.", false),
        ("然后点击停止按钮", "首先打开设置，然后点击“停止”按钮。", true), ("不对换一个", "然后点击停止按钮。", false),
        ("설정을 열고", "먼저 설정을 열고 클릭하세요.", true), ("", "Anything", false),
        // The user talks over it.
        ("click the stop no wait open the mail from yesterday", "Then click the stop button.", false),
    ])
    func itsOwnWordsAreKnown(heard: String, spoken: String, isEcho: Bool) {
        var filter = ScreenGuideEchoFilter()
        let result = filter.isEcho(heard, spoken: spoken, isSpeaking: true)
        #expect(result == isEcho)
    }

    @Test func theyAreStillKnownWhenItHasEnded() {
        var filter = ScreenGuideEchoFilter()
        let during = filter.isEcho("click the stop", spoken: "Then click the stop button.", isSpeaking: true)
        let after = filter.isEcho("click the stop button", spoken: nil, isSpeaking: false)
        // Perhaps the answer to a question.
        let short = filter.isEcho("button", spoken: nil, isSpeaking: false)
        #expect(during && after && !short)
        var other = ScreenGuideEchoFilter()
        let isKnown = other.isEcho("click the stop button", spoken: nil, isSpeaking: true)
        #expect(!isKnown)
    }
}
