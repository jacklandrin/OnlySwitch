import Foundation
import Testing
@testable import ScreenGuide

/// Submitting a field, which people do with Return.
struct ScreenGuideActSubmitTests {
    private static let address = "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD"
    private static func field(
        _ value: String?, _ name: String = "Search", role: String = "AXTextField", change: (inout ScreenGuideElementFacts) -> Void = { _ in }
    ) -> ScreenGuideElementFacts {
        ActFixture.field(name, value: value, role: role) { $0.actions = ["AXConfirm"]; $0.subrole = "AXSearchField"; change(&$0) }
    }
    private func decide(_ facts: ScreenGuideElementFacts, mayDelete: Bool = false) -> ScreenGuideStepDecision {
        ScreenGuideActStepValidator.decide(
            ScreenGuideModelStep(kind: .submit(1)), in: ActFixture.observation([facts]), generation: 1, targetPID: 42, mayDelete: mayDelete
        )
    }
    private func warnings(_ facts: ScreenGuideElementFacts) -> [ScreenGuideActWarning]? {
        if case let .confirm(step, warnings) = decide(facts), step.operation == .submit { warnings } else { nil }
    }
    private func step(_ operation: ScreenGuideOperation, _ facts: ScreenGuideElementFacts) -> ScreenGuideStep {
        ScreenGuideStep(generation: 1, elementID: 1, operation: operation, facts: facts)
    }
    private func prompt(_ facts: ScreenGuideElementFacts, _ records: [ScreenGuideActRecord] = []) -> String {
        ScreenGuideActPrompt.prompt(messages: ["Weather"], appName: "A", records: records, observation: ActFixture.observation([facts]))
    }

    @Test func aSearchIsSubmittedWithoutAWarning() {
        #expect(warnings(Self.field("weather")) == [])
        #expect(warnings(Self.field("site:example.com weather") { $0.subrole = ""; $0.identifier = Self.address }) == [])
        #expect(warnings(Self.field("https://example.com/?q=天气")) == [])
    }

    @Test(arguments: ["localhost:3000", "example.com:8080/a", "define:word", "weather: tomorrow", "12:30"])
    func isOnlyASearchOrAPage(value: String) { #expect(warnings(Self.field(value)) == []) }

    /// In a chat, Return sends.
    @Test func otherFieldsMaySend() {
        #expect(warnings(Self.field("Hi", "Message") { $0.subrole = "" }) == [.sends])
        #expect(ScreenGuideActWarning.sends.isSerious)
    }

    @Test(arguments: ["facetime://a@example.com", "MAILTO:a@example.com", " file:///etc", "shortcuts://run", "x-apple.systempreferences:com.apple.preference", "webcal:example.com", "tel:123"])
    func anotherAppIsRisky(value: String) { #expect(warnings(Self.field(value)) == [.risky]) }

    @Test(arguments: ["", "  ", nil, "javascript:alert(1)", " Java\u{200B}Script:alert(1)", "java\tscript:x", "data:text/html,x"])
    func isNotOffered(value: String?) {
        #expect(decide(Self.field(value)) == .end(.unavailableStep))
        #expect(!prompt(Self.field(value)).contains(#""submit"]"#))
    }

    @Test func onlyFieldsOfOneLineThatKnowIt() {
        #expect(decide(Self.field("a", role: "AXTextArea")) == .end(.unavailableStep))
        #expect(decide(Self.field("a") { $0.actions = [] }) == .end(.unavailableStep))
        #expect(prompt(Self.field("a")).contains(#""submit"]"#))
    }

    @Test func theUsualBlocksHold() {
        #expect(decide(Self.field("a", "Card number")) == .end(.blocked(.payment)))
        #expect(decide(Self.field("a", "Password")) == .end(.blocked(.password)))
        #expect(warnings(Self.field("a") { $0.dialogTexts = ["Delete this note?"] }) == [.deletes])
    }

    @Test func browsersAlwaysAsk() {
        let step = step(.submit, Self.field("a"))
        #expect(!ScreenGuideActPolicy.runsUnattended(step, warnings: [], bundleID: "com.apple.Safari"))
        #expect(ScreenGuideActPolicy.runsUnattended(step, warnings: [], bundleID: "com.apple.Music"))
    }

    @Test func theUserSeesWhatIsSubmitted() {
        #expect(step(.submit, Self.field("weather")).shownText == "weather")
        #expect(step(.press, Self.field("weather")).shownText == nil)
        #expect(step(.replaceText("a"), Self.field("b")).shownText == "a")
    }

    @Test(arguments: ScreenGuideStepOutcome.allCases) func nothingFollows(outcome: ScreenGuideStepOutcome) {
        #expect(!ScreenGuideActBatch.continues(after: .submit, outcome: outcome, wasAnswered: true))
        let facts = Self.field("a")
        #expect(!ScreenGuideActBatch.mayFollow(step(.press, facts), after: step(.submit, facts), in: ActFixture.observation([facts])))
    }

    @Test func typingIsToldApartFromSearching() {
        let facts = Self.field("weather")
        let hint = "if the results are not shown yet"
        for (operation, outcome) in [(ScreenGuideOperation.replaceText("weather"), ScreenGuideStepOutcome.textMatches), (.focus, .focused)] {
            let record = ScreenGuideActRecord(step: step(operation, Self.field("")), outcome: outcome)
            #expect(prompt(facts, [record]).contains(hint))
            // Not again once it was submitted, and never where Return may send.
            let submitted = ScreenGuideActRecord(step: step(.submit, facts), outcome: .unconfirmed)
            #expect(!prompt(facts, [record, submitted]).contains(hint))
            let message = ScreenGuideActRecord(step: step(operation, Self.field("") { $0.subrole = "" }), outcome: outcome)
            #expect(!prompt(facts, [message]).contains(hint))
        }
    }
}
