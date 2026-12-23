import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

struct ScreenGuideActionLogicTests {
    private let offered = [
        ScreenGuideSwitch(id: "darkMode", modelName: "Dark Mode", title: "Dunkelmodus"),
        ScreenGuideSwitch(id: "bluetooth", modelName: "Bluetooth", title: "Bluetooth", offWarningKey: "W"),
    ]

    private func validate(_ proposals: [(String, Bool)]) -> [ScreenGuideAction] {
        ScreenGuideActionValidator.validate(proposals.map { .init(id: $0.0, isOn: $0.1) }, offered: offered)
    }

    @Test func onlyOfferedSwitchesPassAndTitlesComeFromTheApp() {
        #expect(validate([("emptyTrash", true), ("darkmode", true), ("darkMode", true)]) == [
            ScreenGuideAction(switchID: "darkMode", title: "Dunkelmodus", isOn: true),
        ])
        #expect(ScreenGuideActionValidator.validate([.init(id: "darkMode", isOn: true)], offered: []).isEmpty)
    }

    @Test func duplicatesMergeAndContradictionsAreDropped() {
        #expect(validate([("darkMode", true), ("darkMode", true)]).count == 1)
        #expect(validate([("darkMode", true), ("bluetooth", true), ("darkMode", false)]).map(\.switchID) == ["bluetooth"])
    }

    @Test func warningsAppearOnlyWhenTurningOff() {
        #expect(validate([("bluetooth", false)]).first?.warningKey == "W")
        #expect(validate([("bluetooth", true)]).first?.warningKey == nil)
    }

    @Test func theListIsCapped() {
        let many = (0..<9).map { ScreenGuideSwitch(id: "\($0)", modelName: "", title: "") }
        let actions = ScreenGuideActionValidator.validate(many.map { .init(id: $0.id, isOn: true) }, offered: many)
        #expect(actions.map(\.switchID) == ["0", "1", "2", "3", "4", "5"])
    }

    @Test func theParserSkipsMalformedActions() throws {
        let reply = try ScreenGuideReplyParser.parse(
            #"{"answer":"OK","actions":[{"id":"darkMode","on":true},{"id":"mute","on":"yes"},{"id":"mute"},7]}"#
        )
        #expect(reply.actions == [ScreenGuideActionProposal(id: "darkMode", isOn: true)])
        #expect(try ScreenGuideReplyParser.parse(#"{"answer":"OK","actions":"none"}"#).actions.isEmpty)
        #expect(try ScreenGuideReplyParser.parse(#"{"answer":"OK"}"#).actions.isEmpty)
    }

    @Test func thePromptListsOnlyIdentifiersAndEnglishNames() {
        let prompt = ScreenGuidePrompt.systemInstructions(switches: offered)
        #expect(prompt.contains("darkMode: Dark Mode") && !prompt.contains("Dunkelmodus"))
        #expect(!ScreenGuidePrompt.systemInstructions().contains("\"actions\""))
    }

    // MARK: Execution

    private func run(
        _ isOn: Bool, reads: [Bool], reliable: Bool = true, error: (any Error)? = nil
    ) async -> (ScreenGuideActionOutcome, sets: [Bool]) {
        let reads = LockIsolated(reads)
        let sets = LockIsolated<[Bool]>([])
        let control = ScreenGuideSwitchControl(
            isOn: { reads.withValue { $0.count > 1 ? $0.removeFirst() : $0[0] } },
            set: { value in
                sets.withValue { $0.append(value) }
                if let error { throw error }
            },
            offReadingIsReliable: reliable
        )
        let outcome = await ScreenGuideActionExecutor.perform(isOn, on: control, clock: ImmediateClock()) { _ in .needsSetup }
        return (outcome, sets.value)
    }

    @Test func anUnchangedStateIsLeftAlone() async {
        let result = await run(true, reads: [true])
        #expect(result == (.alreadySet, []))
    }

    @Test func anUnreliableOffReadingIsSetAnyway() async {
        #expect(await run(false, reads: [false], reliable: false) == (.changed, [false]))
        #expect(await run(false, reads: [false]) == (.alreadySet, []))
        #expect(await run(true, reads: [true], reliable: false) == (.alreadySet, []))
    }

    @Test func aSlowChangeIsConfirmedByReadingAgain() async {
        #expect(await run(true, reads: [false, false, false, true]) == (.changed, [true]))
    }

    @Test func aChangeThatNeverShowsIsNotReportedAsDone() async {
        #expect(await run(true, reads: [false]) == (.unconfirmed, [true]))
    }

    @Test func anErrorAfterTheChangeIsNotAFailure() async {
        let error = CocoaError(.fileNoSuchFile)
        #expect(await run(true, reads: [false, true], error: error) == (.changed, [true]))
        #expect(await run(false, reads: [true, false], reliable: false, error: error) == (.needsSetup, [false]))
    }

    @Test func aThrownErrorIsMapped() async {
        #expect(await run(true, reads: [false], error: CocoaError(.fileNoSuchFile)) == (.needsSetup, [true]))
    }
}
