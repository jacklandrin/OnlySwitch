import Dependencies

/// The files with what the user asked to have remembered. Nothing in them is ever logged.
public struct ScreenGuideMemoryClient: Sendable {
    public var isOn: @Sendable () -> Bool
    public var setIsOn: @Sendable (Bool) -> Void
    /// The newest first.
    public var load: @Sendable () async -> [ScreenGuideMemory]
    /// Without an identifier, a new one. False when it could not be written.
    public var save: @Sendable (ScreenGuideMemory) async -> Bool
    /// Moves the file to the Trash.
    public var delete: @Sendable (ScreenGuideMemory.ID) async -> Bool
    public var showFolder: @Sendable () async -> Void

    public init(
        isOn: @escaping @Sendable () -> Bool = { false }, setIsOn: @escaping @Sendable (Bool) -> Void = { _ in },
        load: @escaping @Sendable () async -> [ScreenGuideMemory] = { [] },
        save: @escaping @Sendable (ScreenGuideMemory) async -> Bool = { _ in false },
        delete: @escaping @Sendable (ScreenGuideMemory.ID) async -> Bool = { _ in false }, showFolder: @escaping @Sendable () async -> Void = {}
    ) {
        self.isOn = isOn; self.setIsOn = setIsOn; self.load = load; self.save = save; self.delete = delete; self.showFolder = showFolder
    }
}

// The live value is supplied by AppFeature through `withDependencies`. Without one, there are no memories.
extension ScreenGuideMemoryClient: TestDependencyKey { public static let testValue = Self() }

public extension DependencyValues {
    var screenGuideMemory: ScreenGuideMemoryClient {
        get { self[ScreenGuideMemoryClient.self] }
        set { self[ScreenGuideMemoryClient.self] = newValue }
    }
}
