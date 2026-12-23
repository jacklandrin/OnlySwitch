import Foundation

/// A switch the app is willing to change. `title` is localized; `modelName` is the English text the model sees.
public struct ScreenGuideSwitch: Equatable, Sendable {
    public var id: String
    public var modelName: String
    public var title: String
    /// Shown under the item when the action turns this switch off.
    public var offWarningKey: String?

    public init(id: String, modelName: String, title: String, offWarningKey: String? = nil) {
        self.id = id; self.modelName = modelName; self.title = title; self.offWarningKey = offWarningKey
    }
}

/// Unvalidated model output.
public struct ScreenGuideActionProposal: Equatable, Sendable {
    public var id: String
    public var isOn: Bool

    public init(id: String, isOn: Bool) { self.id = id; self.isOn = isOn }
}

public struct ScreenGuideAction: Equatable, Sendable {
    public var switchID: String
    public var title: String
    public var isOn: Bool
    public var warningKey: String?

    public init(switchID: String, title: String, isOn: Bool, warningKey: String? = nil) {
        self.switchID = switchID; self.title = title; self.isOn = isOn; self.warningKey = warningKey
    }
}

public enum ScreenGuideActionOutcome: Equatable, Sendable, CaseIterable {
    case changed, alreadySet, unconfirmed, failed, unavailable, needsSetup
}

public struct ScreenGuideActionPlan: Equatable, Sendable {
    public enum Stage: Equatable, Sendable { case proposed, running, finished }
    public struct Item: Equatable, Sendable, Identifiable {
        public var action: ScreenGuideAction
        public var outcome: ScreenGuideActionOutcome?
        public var id: String { action.switchID }
    }

    public var items: [Item]
    public var stage: Stage = .proposed
    /// False for a moment after the plan appears, so a click meant for the question cannot confirm it.
    public var isArmed = false

    init(_ actions: [ScreenGuideAction]) { items = actions.map { Item(action: $0) } }
}

public enum ScreenGuideActionValidator {
    public static let limit = 6

    /// Keeps only switches that were offered. A switch asked to be both on and off is dropped entirely.
    public static func validate(
        _ proposals: [ScreenGuideActionProposal], offered: [ScreenGuideSwitch]
    ) -> [ScreenGuideAction] {
        let known = Dictionary(offered.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let states = Dictionary(grouping: proposals, by: \.id).mapValues { Set($0.map(\.isOn)) }
        var seen = Set<String>()
        let actions = proposals.compactMap { proposal -> ScreenGuideAction? in
            guard let found = known[proposal.id], states[proposal.id]?.count == 1,
                  seen.insert(proposal.id).inserted else { return nil }
            return ScreenGuideAction(
                switchID: found.id, title: found.title, isOn: proposal.isOn,
                warningKey: proposal.isOn ? nil : found.offWarningKey
            )
        }
        return Array(actions.prefix(limit))
    }
}

/// One switch as the executor needs it.
public struct ScreenGuideSwitchControl: Sendable {
    public var isOn: @Sendable () async -> Bool
    public var set: @Sendable (Bool) async throws -> Void
    /// Some switches read as off when their state cannot be read. Those are set even if they already read as off.
    public var offReadingIsReliable: Bool

    public init(
        isOn: @escaping @Sendable () async -> Bool, set: @escaping @Sendable (Bool) async throws -> Void,
        offReadingIsReliable: Bool = true
    ) {
        self.isOn = isOn; self.set = set; self.offReadingIsReliable = offReadingIsReliable
    }
}

public enum ScreenGuideActionExecutor {
    static let readbacks = 20
    static let readbackInterval: Duration = .milliseconds(250)

    /// Reads the state, changes it if needed, then waits up to five seconds for the change to show.
    public static func perform(
        _ isOn: Bool, on control: ScreenGuideSwitchControl, clock: any Clock<Duration>,
        failure: @Sendable (any Error) -> ScreenGuideActionOutcome = { _ in .failed }
    ) async -> ScreenGuideActionOutcome {
        if await control.isOn() == isOn, isOn || control.offReadingIsReliable { return .alreadySet }
        do { try await control.set(isOn) } catch {
            // Some scripts fail after the change, for example when Finder is still restarting from the previous one.
            if isOn || control.offReadingIsReliable, await control.isOn() == isOn { return .changed }
            return failure(error)
        }
        for attempt in 0..<readbacks {
            if await control.isOn() == isOn { return .changed }
            guard attempt < readbacks - 1, (try? await clock.sleep(for: readbackInterval)) != nil else { break }
        }
        return .unconfirmed
    }
}
