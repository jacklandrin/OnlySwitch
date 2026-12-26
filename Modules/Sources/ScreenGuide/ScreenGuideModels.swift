import CoreGraphics
import Foundation

public enum ScreenGuideScope: String, CaseIterable, Sendable { case window, display }

/// What was in front when the user asked, recorded before any Screen Guide panel appears.
public struct ScreenGuideContext: Equatable, Sendable {
    public var pid: Int32
    public var appName: String
    public var windowID: UInt32?
    public var displayID: UInt32
    /// From the running app itself. Never sent.
    public var bundleID: String?

    public init(pid: Int32, appName: String, windowID: UInt32?, displayID: UInt32, bundleID: String? = nil) {
        self.pid = pid; self.appName = appName; self.windowID = windowID; self.displayID = displayID; self.bundleID = bundleID
    }
}

public struct ScreenGuideCapture: Equatable, Sendable {
    public var jpeg: Data
    /// The captured window or display in global top-left coordinates, in points.
    public var frame: CGRect

    public init(jpeg: Data, frame: CGRect) { self.jpeg = jpeg; self.frame = frame }
}

public struct ScreenGuideElement: Equatable, Sendable {
    public var labels: [String]
    public var role: String
    public var frame: CGRect

    public init(labels: [String], role: String, frame: CGRect) {
        self.labels = labels; self.role = role; self.frame = frame
    }
}

public struct ScreenGuideTargetHint: Equatable, Sendable {
    public var label: String
    public var role: String?
    /// Fractions of the image, top-left origin. Unvalidated model output.
    public var box: CGRect?
    public var isConfident: Bool

    public init(label: String, role: String? = nil, box: CGRect? = nil, isConfident: Bool = false) {
        self.label = label; self.role = role; self.box = box; self.isConfident = isConfident
    }
}

public struct ScreenGuideReply: Equatable, Sendable {
    public var answer: String
    public var target: ScreenGuideTargetHint?
    public var actions: [ScreenGuideActionProposal] = []
    /// The model understood the question as a request to do something in the front app.
    public var offersAct = false
    /// The model understood the question as asking how to do something that takes several steps.
    public var offersTeach = false
    /// The model understood the question as a request to open or quit an app.
    public var app: ScreenGuideAppRequest?
    /// The app a run has to open first.
    public var startApp: String?
    /// The model understood the question as one about the last run.
    public var continues = false
    /// The model understood the question as one about what is remembered.
    public var memory: ScreenGuideMemoryRequest?
    /// The model understood the question as a request to give the matter to a coding agent.
    public var delegate: ScreenGuideDelegateDraft?
}

public struct ScreenGuideDestination: Equatable, Sendable {
    public var id: String
    public var displayName: String
    /// The model runs on this Mac, so nothing leaves it.
    public var isLocal: Bool

    public init(id: String, displayName: String, isLocal: Bool = false) { self.id = id; self.displayName = displayName; self.isLocal = isLocal }
}

public struct ScreenGuideModelChoice: Hashable, Sendable {
    public var provider: String
    public var model: String

    public init(provider: String, model: String) { self.provider = provider; self.model = model }
}

public struct ScreenGuideModelGroup: Equatable, Identifiable, Sendable {
    /// The provider's identifier.
    public var id: String
    public var title: String
    public var models: [String]

    public init(id: String, title: String, models: [String]) { self.id = id; self.title = title; self.models = models }
}

/// How hard the model is asked to think. Without one, each provider keeps what it does anyway.
public enum ScreenGuideEffort: Equatable, Sendable { case low }

public struct ScreenGuideModelRequest: Equatable, Sendable {
    public var systemInstructions: String
    public var prompt: String
    /// Nil when no picture is sent.
    public var jpeg: Data?
    /// A second picture to draw from. Places always mean the first one.
    public var reference: Data?
    /// Nil asks the model selected for questions.
    public var model: ScreenGuideModelChoice?
    public var effort: ScreenGuideEffort?
    /// Also covers hidden reasoning on some models. A provider may allow less.
    public var maximumOutputTokens: Int
    /// Where the request may go. When set and its model sends elsewhere now, nothing is sent.
    public var destinationID: String?

    public init(
        systemInstructions: String, prompt: String, jpeg: Data?, reference: Data? = nil, model: ScreenGuideModelChoice? = nil, effort: ScreenGuideEffort? = nil,
        maximumOutputTokens: Int = 4096, destinationID: String? = nil
    ) {
        self.systemInstructions = systemInstructions; self.prompt = prompt; self.jpeg = jpeg; self.reference = reference
        self.model = model; self.effort = effort; self.maximumOutputTokens = maximumOutputTokens
        self.destinationID = destinationID
    }
}

public enum ScreenGuideFailure: Error, Equatable, Sendable, CaseIterable {
    case noModel, missingCredentials, screenRecordingDenied, visionUnsupported, timedOut, badReply, captureFailed, requestFailed
    case rateLimited, usageLimitReached
}
