import Foundation
import Testing
@testable import ScreenGuide

/// The pure rules behind several steps per reply.
struct ScreenGuideActBatchRulesTests {
    private static let operations: [ScreenGuideOperation] = [
        .press, .choose, .focus, .replaceText("a"), .insertText("a"), .reveal, .page(up: true), .page(up: false),
    ]

    private func record(
        _ generation: Int, _ index: Int = 0, _ operation: ScreenGuideOperation = .press,
        _ outcome: ScreenGuideStepOutcome = .unconfirmed, answered: Bool = true
    ) -> ScreenGuideActRecord {
        ScreenGuideActRecord(step: ScreenGuideStep(
            generation: generation, index: index, elementID: index + 1, operation: operation, facts: ActFixture.button("B\(index)")
        ), outcome: outcome, wasAnswered: answered)
    }

    private func settled(_ records: [ScreenGuideActRecord], unchanged: Int = 0) -> [ScreenGuideStepOutcome] {
        ScreenGuideActBatch.settled(records, unchanged: unchanged).map(\.outcome)
    }

    // MARK: Identity

    @Test func aStepIsKnownByItsLookAndItsPlaceInTheReply() {
        let step = ScreenGuideStep(generation: 3, index: 2, elementID: 9, operation: .press, facts: ActFixture.button("New"))
        #expect(step.id == ScreenGuideStep.ID(3, 2))
        #expect(ScreenGuideStep.ID(3) == ScreenGuideStep.ID(3, 0))
        #expect(ScreenGuideStep.ID(3, 2) != ScreenGuideStep.ID(2, 3))
        #expect(ScreenGuideStep(generation: 3, elementID: 9, operation: .press, facts: ActFixture.button("New")).index == 0)
        #expect(ScreenGuideActRecord(step: step, outcome: .changed).id == step.id)
        #expect(ScreenGuideActRecord(step: step, outcome: .changed).wasAnswered)
    }

    // MARK: Going on

    @Test(arguments: ScreenGuideStepOutcome.allCases, operations)
    func onlyWhatIsPlainlyFineGoesOn(outcome: ScreenGuideStepOutcome, operation: ScreenGuideOperation) {
        let expected = switch outcome {
        case .textMatches, .focused, .changed: true
        // A calculator's key never changes itself.
        case .unconfirmed: operation == .press
        case .gone, .windowChanged, .scrolled, .failed, .leftToUser, .notDone: false
        }
        #expect(ScreenGuideActBatch.continues(after: operation, outcome: outcome, wasAnswered: true) == expected)
        #expect(ScreenGuideActBatch.continues(after: operation, outcome: outcome, wasAnswered: false) == false)
    }

    // MARK: Settling

    /// A button seldom changes itself. What it did shows in the window.
    @Test(arguments: ScreenGuideStepOutcome.allCases, operations)
    func onlyUncertainPressesAndChoicesSettle(outcome: ScreenGuideStepOutcome, operation: ScreenGuideOperation) {
        let settles = outcome == .unconfirmed && [.press, .choose].contains(operation)
        #expect(settled([record(1, 0, operation, outcome)]) == [settles ? .windowChanged : outcome])
        #expect(settled([record(1, 0, operation, outcome)], unchanged: 1) == [outcome])
    }

    @Test func everyUncertainPressOfTheReplySettles() {
        #expect(settled([record(2, 0), record(2, 1, .press, .changed), record(2, 2), record(2, 3, .focus)])
            == [.windowChanged, .changed, .windowChanged, .unconfirmed])
    }

    @Test func anOlderReplyIsLeftAlone() {
        #expect(settled([record(1), record(2)]) == [.unconfirmed, .windowChanged])
        #expect(settled([record(1), record(2, 0, .press, .leftToUser)]) == [.unconfirmed, .leftToUser])
    }

    /// The change could be the work of another step of the same reply.
    @Test func anUnansweredPressSettlesOnlyWhenItWasAlone() {
        #expect(settled([record(1, 0, answered: false)]) == [.windowChanged])
        #expect(settled([record(1), record(2, 0, answered: false)]) == [.unconfirmed, .windowChanged])
        #expect(settled([record(1, 0), record(1, 1, answered: false)]) == [.windowChanged, .unconfirmed])
        #expect(settled([record(1, 0, .press, .changed), record(1, 1, .choose, answered: false)]) == [.changed, .unconfirmed])
    }

    @Test func nothingElseOfARecordChanges() {
        let records = [record(1, 0), record(1, 1, answered: false)]
        let after = ScreenGuideActBatch.settled(records, unchanged: 0)
        #expect(after.map(\.step) == records.map(\.step) && after.map(\.wasAnswered) == [true, false])
        #expect(ScreenGuideActBatch.settled([], unchanged: 0).isEmpty)
    }
}

/// When the controls alone tell the model enough. In doubt a picture is sent, as before.
struct ScreenGuideActPictureTests {
    private static let enough = [ActFixture.button("One"), ActFixture.button("Two"), ActFixture.button("Three")]

    private func isNeeded(
        _ facts: [ScreenGuideElementFacts] = enough, bundleID: String? = "com.apple.Notes", records: [ScreenGuideActRecord] = [],
        unchanged: Int = 0, wanted: Bool = false, change: (inout ScreenGuideObservation) -> Void = { _ in }
    ) -> Bool {
        var observation = ActFixture.observation(facts, bundleID: bundleID)
        change(&observation)
        return ScreenGuideActPicture.isNeeded(for: observation, records: records, unchanged: unchanged, wanted: wanted)
    }

    private func record(_ outcome: ScreenGuideStepOutcome) -> ScreenGuideActRecord {
        ScreenGuideActRecord(
            step: ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: ActFixture.button("One")), outcome: outcome
        )
    }

    @Test func threeNamedControlsAreEnough() {
        #expect(isNeeded() == false)
        #expect(isNeeded([
            ActFixture.button("One"), ActFixture.field("Title"),
            ActFixture.button("List") { $0.role = "AXScrollArea"; $0.actions = ["AXScrollDownByPage"] },
        ]) == false)
    }

    @Test func eachDoubtAloneAsksForAPicture() {
        #expect(isNeeded(wanted: true))
        #expect(isNeeded { $0.isPartial = true })
        #expect(isNeeded { $0.hasWebArea = true })
        #expect(isNeeded(unchanged: 1))
        #expect(isNeeded([]))
    }

    @Test(arguments: ["com.apple.Safari", "com.google.Chrome", "com.operasoftware.OperaGX", "", nil])
    func browsersAndUnknownAppsNeedOne(bundleID: String?) { #expect(isNeeded(bundleID: bundleID)) }

    @Test(arguments: ScreenGuideStepOutcome.allCases)
    func anUncertainOrFailedStepNeedsOne(outcome: ScreenGuideStepOutcome) {
        #expect(isNeeded(records: [record(outcome)]) == [.unconfirmed, .failed].contains(outcome))
    }

    @Test func theLastAttemptCounts() {
        #expect(isNeeded(records: [record(.unconfirmed), record(.changed)]) == false)
        #expect(isNeeded(records: [record(.changed), record(.failed)]))
        // What the user did is no attempt, so the one before still counts.
        #expect(isNeeded(records: [record(.unconfirmed), record(.leftToUser)]))
    }

    /// Two named buttons and one thing that does not count.
    @Test(arguments: [
        ActFixture.button(""), ActFixture.menuItem("Export…"), ActFixture.button("Text") { $0.role = "AXStaticText" },
        ActFixture.button("Row") { $0.actions = [] }, ActFixture.field("Fixed") { $0.isValueSettable = false; $0.isFocusSettable = false },
    ])
    func onlyNamedUsableControlsOfTheWindowCount(third: ScreenGuideElementFacts) {
        #expect(isNeeded([ActFixture.button("One"), ActFixture.button("Two"), third]))
    }

    @Test func atLeastHalfMustBeNamed() {
        let unnamed = ActFixture.button("")
        #expect(isNeeded(Self.enough + [unnamed, unnamed, unnamed]) == false)
        #expect(isNeeded(Self.enough + [unnamed, unnamed, unnamed, unnamed]))
        // What cannot be used needs no name.
        #expect(isNeeded(Self.enough + Array(repeating: ActFixture.button("") { $0.role = "AXStaticText"; $0.actions = [] }, count: 9)) == false)
    }
}
