import CoreGraphics
import Foundation
@testable import ScreenGuide

/// A made-up app with pid 42, so no test needs a real one.
enum ActFixture {
    static let context = ScreenGuideContext(pid: 42, appName: "Notes", windowID: 7, displayID: 1, bundleID: "com.apple.Notes")
    static let frame = CGRect(x: 0, y: 0, width: 800, height: 600)

    static func button(_ name: String, change: (inout ScreenGuideElementFacts) -> Void = { _ in }) -> ScreenGuideElementFacts {
        var facts = ScreenGuideElementFacts(pid: 42, role: "AXButton", frame: CGRect(x: 10, y: 10, width: 80, height: 24))
        facts.labels = name.isEmpty ? [] : [name]
        facts.actions = ["AXPress"]
        change(&facts)
        return facts
    }

    static func field(
        _ name: String, value: String? = "", role: String = "AXTextField", change: (inout ScreenGuideElementFacts) -> Void = { _ in }
    ) -> ScreenGuideElementFacts {
        var facts = ScreenGuideElementFacts(pid: 42, role: role, frame: CGRect(x: 10, y: 50, width: 200, height: 24))
        facts.labels = name.isEmpty ? [] : [name]
        facts.value = value
        facts.isValueSettable = true
        facts.isFocusSettable = true
        facts.selection = 0..<0
        change(&facts)
        return facts
    }

    static func menuItem(_ name: String, change: (inout ScreenGuideElementFacts) -> Void = { _ in }) -> ScreenGuideElementFacts {
        button(name) { $0.role = "AXMenuItem"; $0.path = ["File"]; $0.actions = ["AXPress", "AXPick"]; change(&$0) }
    }

    /// Ids start at 1, in order.
    static func observation(
        _ facts: [ScreenGuideElementFacts], jpeg: Data = Data([1]), bundleID: String? = "com.apple.Notes"
    ) -> ScreenGuideObservation {
        ScreenGuideObservation(
            windowID: 7, windowFrame: frame, windowTitle: "Untitled",
            elements: facts.enumerated().map { ScreenGuideActElement(id: $0.offset + 1, facts: $0.element) }, jpeg: jpeg, bundleID: bundleID
        )
    }

    static func step(_ body: String) -> String { #"{"step":{\#(body)}}"# }
}

/// A model that gives its whole reply at once.
func answering(
    _ reply: @escaping @Sendable (ScreenGuideModelRequest) async throws -> String
) -> @Sendable (ScreenGuideModelRequest) -> AsyncThrowingStream<ScreenGuideModelEvent, any Error> {
    { request in
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    continuation.yield(.completed(try await reply(request)))
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension ScreenGuideFeature.State {
    /// What a complete answer changes, apart from what it offers.
    mutating func finish(_ answer: String) {
        phase = .answered(answer)
        turns.append(ScreenGuideTurn(
            question: question.trimmingCharacters(in: .whitespacesAndNewlines), answer: answer, destinationID: "claude"
        ))
    }
}
