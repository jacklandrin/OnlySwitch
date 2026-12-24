import ComposableArchitecture
import Foundation

/// Reads and operates the front app through Accessibility. Each run has its own identifier, and references to
/// controls never leave the client.
@DependencyClient
public struct ScreenGuideActClient: Sendable {
    /// Whether a run may be offered for this app at all.
    public var isAvailable: @Sendable (ScreenGuideContext) async -> Bool = { _ in false }
    /// Why nothing may be done now, although nothing was read: the user has gone elsewhere or is typing a password.
    public var block: @Sendable (ScreenGuideContext) async -> ScreenGuideActBlock? = { _ in .noAccess }
    /// Reads the front window again, without a picture. Throws `ScreenGuideActEnd`.
    public var observe: @Sendable (_ run: UUID, _ generation: Int, ScreenGuideContext) async throws -> ScreenGuideObservation
    /// Takes a picture of the observed window, only when one is about to be sent.
    public var picture: @Sendable (_ run: UUID, ScreenGuideContext, _ windowID: UInt32) async throws -> Data
    /// OnlySwitch's desktop pet alone, or nil while it is hidden.
    public var petPicture: @Sendable () async -> Data? = { nil }
    /// What Accessibility finds at each place where a pointer step goes down, in order, and nil where it finds nothing.
    /// Throws `ScreenGuideActEnd`.
    public var pointerFacts: @Sendable (_ run: UUID, ScreenGuideStep) async throws -> [ScreenGuideElementFacts?]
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
