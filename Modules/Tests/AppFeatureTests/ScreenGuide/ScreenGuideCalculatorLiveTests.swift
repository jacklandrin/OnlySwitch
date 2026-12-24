import AppKit
import Foundation
@testable import ScreenGuide
import Testing
@testable import AppFeature

/// The real engine on the real Calculator, through Accessibility only. Opens Calculator and brings it to the front, so it
/// runs only when asked for: `TEST_RUNNER_SKYWALK_LIVE=1 xcodebuild …`. The test host needs Accessibility access.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SKYWALK_LIVE"] == "1"), .timeLimit(.minutes(1)))
struct ScreenGuideCalculatorLiveTests {
    /// Labels depend on the language, identifiers on the version.
    private static let keys: [Set<String>] = [
        ["1", "One"], ["2", "Two"], ["Add", "+", "加", "Addieren", "Plus"], ["7", "Seven"], ["Equals", "=", "等于", "Gleich"],
    ]

    @Test func aSumInOneBatch() async throws {
        let url = try #require(await NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.calculator"))
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let pid = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration).processIdentifier
        for _ in 0..<50 where await ScreenGuideActClient.environment(of: pid).frontPID != pid || ScreenGuideWindows.all(of: pid).isEmpty {
            try await Task.sleep(for: .milliseconds(100))
        }
        let engine = ScreenGuideActEngine(
            backend: ScreenGuideSystemAX(), windows: { ScreenGuideWindows.all(of: $0) },
            environment: { await ScreenGuideActClient.environment(of: $0) }
        )
        let run = UUID()
        defer { engine.stop(run) }
        let seen = try await engine.observe(run: run, generation: 1, pid: pid)
        let steps = Self.keys.enumerated().compactMap { index, names in
            seen.elements.first { $0.facts.role == "AXButton" && !names.isDisjoint(with: $0.facts.labels + [$0.facts.identifier]) }.map {
                ScreenGuideStep(generation: 1, index: index, elementID: $0.id, operation: .press, facts: $0.facts)
            }
        }
        try #require(steps.count == Self.keys.count, "found \(steps.count) of \(Self.keys.count) keys")

        var taken = 0
        var end = "complete"
        for (index, step) in steps.enumerated() {
            if index > 0, !ScreenGuideActBatch.mayFollow(step, after: steps[index - 1], in: seen) { end = "mayNotFollow"; break }
            let result = await engine.perform(run: run, step: step, pid: pid)
            guard case let .performed(outcome) = result else { end = "\(result)"; break }
            taken += 1
            guard ScreenGuideActBatch.continues(after: step.operation, outcome: outcome, wasAnswered: true) else {
                end = "outcome \(outcome.rawValue)"
                break
            }
        }
        #expect(taken == steps.count && end == "complete", "took \(taken) of \(steps.count), ended: \(end)")
    }
}
