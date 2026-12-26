import ComposableArchitecture
import CoreGraphics

public enum ScreenGuideModelEvent: Equatable, Sendable {
    /// The model is thinking and has written nothing yet.
    case working
    /// The next piece of the raw reply.
    case text(String)
    /// The whole raw reply, or an empty string when the pieces are all there is.
    case completed(String)
}

@DependencyClient
public struct ScreenGuideModelClient: Sendable {
    /// Where the selected model sends requests, or nil when no model is selected.
    public var destination: @Sendable () -> ScreenGuideDestination? = { nil }
    /// Where a model other than the selected one sends requests, or nil when its provider is not known.
    public var destinationOf: @Sendable (ScreenGuideModelChoice) -> ScreenGuideDestination? = { _ in nil }
    /// The selection is shared with Only Agent.
    public var selected: @Sendable () -> ScreenGuideModelChoice? = { nil }
    public var select: @Sendable (ScreenGuideModelChoice) -> Void
    /// Something a session depends on may have changed: the selected model, a setting or VoiceOver. A new stream per call.
    public var changes: @Sendable () -> AsyncStream<Void> = { .finished }
    /// Providers without models are left out.
    public var available: @Sendable () async -> [ScreenGuideModelGroup] = { [] }
    /// The whole reply at once, for one step of a run or a lesson.
    public var ask: @Sendable (ScreenGuideModelRequest) async throws -> String
    /// The reply to a question as it is written. Fails with `ScreenGuideFailure`; ending the stream early cancels the request.
    public var stream: @Sendable (ScreenGuideModelRequest) -> AsyncThrowingStream<ScreenGuideModelEvent, any Error> = { _ in .finished() }
}

@DependencyClient
public struct ScreenGuideScreenClient: Sendable {
    public var hasScreenRecording: @Sendable () -> Bool = { false }
    /// Shows the system prompt. Call only from an explicit user action.
    public var requestScreenRecording: @Sendable () async -> Void
    public var openScreenRecordingSettings: @Sendable () async -> Void
    public var hasAccessibility: @Sendable () -> Bool = { false }
    public var requestAccessibility: @Sendable () async -> Void
    /// What is in front now, or nil when that is OnlySwitch itself.
    public var frontContext: @Sendable () async -> ScreenGuideContext? = { nil }
    public var capture: @Sendable (ScreenGuideContext, ScreenGuideScope) async throws -> ScreenGuideCapture
    /// Labelled controls in the front window. Empty without Accessibility access.
    public var elements: @Sendable (ScreenGuideContext) async -> [ScreenGuideElement] = { _ in [] }
    /// The window's current global frame, or nil once it is closed, hidden, on another Space or behind another app.
    public var windowFrame: @Sendable (UInt32) async -> CGRect? = { _ in nil }
}

@DependencyClient
public struct ScreenGuidePreferencesClient: Sendable {
    public var scope: @Sendable () -> ScreenGuideScope = { .window }
    public var setScope: @Sendable (ScreenGuideScope) -> Void
    public var hasConsent: @Sendable (_ destinationID: String) -> Bool = { _ in false }
    public var recordConsent: @Sendable (_ destinationID: String) -> Void
    public var resetConsent: @Sendable () -> Void
    public var speaksReplies: @Sendable () -> Bool = { false }
    public var setSpeaksReplies: @Sendable (Bool) -> Void
    public var allowsSwitchControl: @Sendable () -> Bool = { false }
    public var setAllowsSwitchControl: @Sendable (Bool) -> Void
    /// Whether a question may open or quit an app it names.
    public var allowsAppControl: @Sendable () -> Bool = { false }
    public var setAllowsAppControl: @Sendable (Bool) -> Void
    /// A BCP 47 identifier, or nil to follow the app language.
    public var speechLocale: @Sendable () -> String? = { nil }
    public var setSpeechLocale: @Sendable (String?) -> Void
    /// Whether a tap of the talk shortcut keeps listening. Off unless the user turned it on after reading what it does.
    public var allowsOpenListening: @Sendable () -> Bool = { false }
    public var setAllowsOpenListening: @Sendable (Bool) -> Void
    /// Off unless the user turned it on after reading what it does.
    public var allowsAct: @Sendable () -> Bool = { false }
    public var setAllowsAct: @Sendable (Bool) -> Void
    /// Whether ordinary steps of a run go without a confirmation. Means nothing while `allowsAct` is off.
    public var actsWithoutConfirming: @Sendable () -> Bool = { false }
    public var setActsWithoutConfirming: @Sendable (Bool) -> Void
    /// The model for operating apps, or nil for the one that answers questions.
    public var actModel: @Sendable () -> ScreenGuideModelChoice? = { nil }
    public var setActModel: @Sendable (ScreenGuideModelChoice?) -> Void
}

// Live values are supplied by AppFeature through `withDependencies`.
extension ScreenGuideModelClient: TestDependencyKey { public static let testValue = Self() }
extension ScreenGuideScreenClient: TestDependencyKey { public static let testValue = Self() }
extension ScreenGuidePreferencesClient: TestDependencyKey { public static let testValue = Self() }

public extension DependencyValues {
    var screenGuideModel: ScreenGuideModelClient {
        get { self[ScreenGuideModelClient.self] }
        set { self[ScreenGuideModelClient.self] = newValue }
    }
    var screenGuideScreen: ScreenGuideScreenClient {
        get { self[ScreenGuideScreenClient.self] }
        set { self[ScreenGuideScreenClient.self] = newValue }
    }
    var screenGuidePreferences: ScreenGuidePreferencesClient {
        get { self[ScreenGuidePreferencesClient.self] }
        set { self[ScreenGuidePreferencesClient.self] = newValue }
    }
}
