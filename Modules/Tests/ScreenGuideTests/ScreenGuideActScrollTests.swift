import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// What the model is told about scrolling that did not work.
struct ScreenGuideActScrollTests {
    private static let list = ActFixture.button("") { $0.role = "AXScrollArea"; $0.actions = ["AXScrollUpByPage", "AXScrollDownByPage"] }
    private static func record(_ operation: ScreenGuideOperation, _ outcome: ScreenGuideStepOutcome) -> ScreenGuideActRecord {
        ScreenGuideActRecord(step: ScreenGuideStep(generation: 1, elementID: 1, operation: operation, facts: list), outcome: outcome)
    }
    private func prompt(_ records: [ScreenGuideActRecord], _ facts: ScreenGuideElementFacts = list) -> String {
        ScreenGuideActPrompt.prompt(messages: ["Find it"], appName: "A", records: records, observation: ActFixture.observation([facts]))
    }

    @Test func whatDidNotScrollIsNotOfferedThatWay() {
        #expect(prompt([]).contains(#"["page"]"#))
        let down = Self.record(.page(up: false), .notMoved), up = Self.record(.page(up: true), .failed)
        #expect(prompt([down]).contains(#"["page up"]"#) && prompt([down]).contains("nothing moved"))
        #expect(!prompt([down, up]).contains(#""can""#))
        // Another place, and after something was done.
        var other = Self.list
        other.frame.origin.y += 50
        #expect(prompt([down], other).contains(#"["page"]"#))
        #expect(prompt([down, Self.record(.press, .changed)]).contains(#"["page"]"#))
        #expect(prompt([Self.record(.page(up: false), .scrolled)]).contains(#"["page"]"#))
    }

    @Test func onlyOfferedDirectionsAreTold() {
        var facts = Self.list
        facts.actions = ["AXScrollDownByPage"]
        #expect(prompt([], facts).contains(#"["page down"]"#))
    }

    @Test func anotherTryIsLeftAfterFailedScrolling() {
        #expect(ScreenGuideActBatch.maximumUnchanged(after: [Self.record(.page(up: false), .notMoved)]) == 3)
        #expect(ScreenGuideActBatch.maximumUnchanged(after: [Self.record(.press, .failed)]) == 2)
        #expect(ScreenGuideActBatch.maximumUnchanged(after: []) == 2)
    }
}
