import ComposableArchitecture
import Foundation

/// Reads and operates the front app through Accessibility. Each run has its own identifier, and references to
/// controls never leave the client.
@DependencyClient
public struct ScreenGuideActClient: Sendable {
    /// Whether a run may be offered for this app at all.
    public var isAvailable: @Sendable (ScreenGuideContext) async -> Bool = { _ in false }
    /// Reads the front window again. Throws `ScreenGuideActEnd`.
    public var observe: @Sendable (_ run: UUID, _ generation: Int, ScreenGuideContext) async throws -> ScreenGuideObservation
    /// Checks everything again, does one thing at most, and reads the result back. Never repeats an attempt.
    public var perform: @Sendable (_ run: UUID, ScreenGuideStep) async -> ScreenGuideStepResult = { _, _ in .skipped }
    /// Takes effect before it returns: a call that has already begun ends, and nothing starts after it.
    public var stop: @Sendable (_ run: UUID) -> Void
}

extension ScreenGuideActClient: TestDependencyKey { public static let testValue = Self() }

public extension DependencyValues {
    var screenGuideAct: ScreenGuideActClient {
        get { self[ScreenGuideActClient.self] }
        set { self[ScreenGuideActClient.self] = newValue }
    }
}
