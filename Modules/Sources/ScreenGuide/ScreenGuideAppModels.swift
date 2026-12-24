import ComposableArchitecture
import Foundation

/// What the question asks for, as the model understood it. Unvalidated model output.
public struct ScreenGuideAppRequest: Equatable, Sendable {
    public enum Operation: String, Sendable { case open, quit }
    static let nameLimit = 100

    public var operation: Operation
    /// The app's name as the user said it.
    public var name: String

    public init(operation: Operation, name: String) { self.operation = operation; self.name = name }
}

/// One launch of an app. The system reuses process numbers, so the time is part of it.
public struct ScreenGuideAppProcess: Equatable, Sendable {
    public var pid: Int32
    public var launchDate: Date?

    public init(pid: Int32, launchDate: Date?) { self.pid = pid; self.launchDate = launchDate }
}

/// An app on this Mac. Read from the Mac itself, and never sent or logged.
public struct ScreenGuideApp: Equatable, Sendable, Identifiable {
    public var bundleID: String
    public var url: URL
    /// What Finder calls it.
    public var title: String
    /// In every language the app has a name for.
    public var names: [String]
    /// Nil while it is not running.
    public var process: ScreenGuideAppProcess?
    /// False for Finder and OnlySwitch.
    public var canQuit: Bool

    public var id: String { bundleID }

    public init(
        bundleID: String, url: URL, title: String, names: [String], process: ScreenGuideAppProcess? = nil, canQuit: Bool = true
    ) {
        self.bundleID = bundleID; self.url = url; self.title = title; self.names = names; self.process = process; self.canQuit = canQuit
    }
}

public enum ScreenGuideAppOutcome: Equatable, Sendable, CaseIterable {
    case opened, openUnconfirmed, openFailed
    /// `stillOpen` is what an app does that asks about unsaved changes.
    case didQuit, stillOpen, quitFailed, notRunning, cannotQuit
    /// Nothing was tried.
    case notFound, noneRunning, interrupted, turnedOff
}

public struct ScreenGuideAppResult: Equatable, Sendable {
    public var outcome: ScreenGuideAppOutcome
    /// The app's own name, when it is about one app.
    public var title: String?

    public init(_ outcome: ScreenGuideAppOutcome, title: String? = nil) { self.outcome = outcome; self.title = title }
}

@DependencyClient
public struct ScreenGuideAppsClient: Sendable {
    /// Installed and running apps with their names. The list stays on this Mac.
    public var candidates: @Sendable () async -> [ScreenGuideApp] = { [] }
    /// Also brings an app that is already running to the front.
    public var open: @Sendable (ScreenGuideApp) async -> ScreenGuideAppOutcome = { _ in .openFailed }
    /// Asks the app to quit, never forces it, and waits a few seconds for the result.
    public var quit: @Sendable (ScreenGuideApp) async -> ScreenGuideAppOutcome = { _ in .quitFailed }
}

// The live value is supplied by AppFeature through `withDependencies`.
extension ScreenGuideAppsClient: TestDependencyKey { public static let testValue = Self() }

public extension DependencyValues {
    var screenGuideApps: ScreenGuideAppsClient {
        get { self[ScreenGuideAppsClient.self] }
        set { self[ScreenGuideAppsClient.self] = newValue }
    }
}
