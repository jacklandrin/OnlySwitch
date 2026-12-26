import Dependencies

public enum ScreenGuideDelegateFailure: Error, Equatable, Sendable, CaseIterable {
    /// Orca is missing or its signature is not valid. Nothing was run.
    case notInstalled
    /// Nothing was started.
    case notRunning
    /// Orca turned it down, and nothing was started.
    case refused
    /// The project wants a choice about its setup script each time, which only Orca can ask for. Nothing was started.
    case needsSetup
    /// Anything else. The agent may be at work.
    case unknown
}

/// Orca, a separate app that lets coding agents work in copies of the user's projects.
public struct ScreenGuideDelegateClient: Sendable {
    /// The user's setting.
    public var isOn: @Sendable () -> Bool
    public var setIsOn: @Sendable (Bool) -> Void
    /// Orca is installed and its signature is valid.
    public var isAvailable: @Sendable () async -> Bool
    public var targets: @Sendable () async -> Result<ScreenGuideDelegateTargets, ScreenGuideDelegateFailure>
    /// Makes a new worktree and starts an agent in it. Nil when Orca confirmed both.
    public var create: @Sendable (ScreenGuideDelegateOrder) async -> ScreenGuideDelegateFailure?
    /// Brings it to the front, starting it if needed.
    public var openOrca: @Sendable () async -> Void

    public init(
        isOn: @escaping @Sendable () -> Bool = { false }, setIsOn: @escaping @Sendable (Bool) -> Void = { _ in },
        isAvailable: @escaping @Sendable () async -> Bool = { false },
        targets: @escaping @Sendable () async -> Result<ScreenGuideDelegateTargets, ScreenGuideDelegateFailure> = { .failure(.notInstalled) },
        create: @escaping @Sendable (ScreenGuideDelegateOrder) async -> ScreenGuideDelegateFailure? = { _ in .notInstalled },
        openOrca: @escaping @Sendable () async -> Void = {}
    ) {
        self.isOn = isOn; self.setIsOn = setIsOn; self.isAvailable = isAvailable
        self.targets = targets; self.create = create; self.openOrca = openOrca
    }

    /// Whether the model may be told about it.
    func mayDraft() async -> Bool {
        guard isOn() else { return false }
        return await isAvailable()
    }
}

// The live value is supplied by AppFeature through `withDependencies`. Without one, nothing can be handed over.
extension ScreenGuideDelegateClient: TestDependencyKey { public static let testValue = Self() }

public extension DependencyValues {
    var screenGuideDelegate: ScreenGuideDelegateClient {
        get { self[ScreenGuideDelegateClient.self] }
        set { self[ScreenGuideDelegateClient.self] = newValue }
    }
}
