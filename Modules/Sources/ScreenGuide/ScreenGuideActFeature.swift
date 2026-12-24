import ComposableArchitecture
import CoreGraphics
import Foundation

/// One run: look, propose one step, wait for the user or show the step for a moment, act, check, look again.
@Reducer
public struct ScreenGuideActFeature {
    static let maximumSteps = 12
    /// Looks that lead to no step, for example after the window moved, are limited too.
    static let maximumLooks = 20
    /// Time spent looking, thinking and acting. Waiting for the user is not counted.
    static let workLimit: Duration = .seconds(600)
    /// Local models may need to load first.
    static let lookLimit: Duration = .seconds(120)
    static let performLimit: Duration = .seconds(15)
    static let confirmationLimit: Duration = .seconds(60)
    static let handOverLimit: Duration = .seconds(300)
    static let watchInterval: Duration = .milliseconds(500)
    /// How long a step that runs by itself is shown first.
    static let previewTime: Duration = .milliseconds(1500)

    public enum Stage: Equatable, Sendable {
        case offered
        case looking
        case confirming(ScreenGuideStep, [ScreenGuideActWarning])
        /// Shown for a moment before it runs by itself. There is nothing to click but Stop.
        case previewing(ScreenGuideStep)
        case handingOver(ScreenGuideStep, ScreenGuideHandOver)
        case performing(ScreenGuideStep)
        case finished(ScreenGuideActEnd)
    }

    public struct Look: Equatable, Sendable {
        /// Without the picture.
        var observation: ScreenGuideObservation
        /// How many times in a row nothing had changed.
        var unchanged: Int
        var decision: ScreenGuideStepDecision
        var reason: String
    }

    @ObservableState
    public struct State: Equatable {
        public let context: ScreenGuideContext
        /// The user's question, word for word.
        public let goal: String
        /// The offer said that ordinary steps run without asking. A run never does more by itself than its offer said.
        public let isUnattended: Bool
        public var stage: Stage = .offered
        /// False for a moment after something to confirm appears, so an earlier click cannot confirm it.
        public var isArmed = false
        public var records: [ScreenGuideActRecord] = []
        /// The model's explanation of the current step. Shown as the model's words only.
        public var reason = ""
        /// Counts looks and identifies the current one and its step.
        public var generation = 0
        var run: UUID?
        var worked: Duration = .zero
        var last: Look?
        /// Why the run ends once the call that is under way has returned.
        var pendingEnd: ScreenGuideActEnd?

        public init(context: ScreenGuideContext, goal: String, isUnattended: Bool = false) {
            self.context = context; self.goal = goal; self.isUnattended = isUnattended
        }

        public var isStopping: Bool { pendingEnd != nil }
        public var isRunning: Bool {
            switch stage {
            case .offered, .finished: false
            default: true
            }
        }
        /// Global top-left coordinates.
        public var highlight: CGRect? {
            switch stage {
            case let .confirming(step, _), let .previewing(step), let .handingOver(step, _), let .performing(step):
                step.facts.frame.isEmpty ? nil : step.facts.frame
            default: nil
            }
        }
    }

    @CasePathable
    public enum Action: Equatable, Sendable {
        case appeared
        case armed(Int)
        case declineTapped
        case startTapped
        case looked(Int, Result<Look, ScreenGuideActEnd>, Duration)
        case outOfTime(Int)
        /// Carries the step the button was drawn for.
        case confirmTapped(Int)
        case continueTapped(Int)
        case previewEnded(Int)
        case performed(Int, ScreenGuideStepResult, Duration)
        case targetMoved(Int)
        case expired(Int)
        case stopTapped
        case interrupted(ScreenGuideActEnd)
    }

    enum CancelID { case work, wait, speech }

    @Dependency(\.continuousClock) var clock
    @Dependency(\.uuid) var uuid
    @Dependency(\.screenGuideAct) var act
    @Dependency(\.screenGuideModel) var model
    @Dependency(\.screenGuideScreen) var screen
    @Dependency(\.screenGuidePreferences) var preferences
    @Dependency(\.screenGuideSpeaker) var speaker

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .appeared:
                guard state.stage == .offered else { return .none }
                // Also when the offer comes back after a slip of the talk key, during which the time may have passed.
                state.isArmed = false
                return arm(state.generation)

            case let .armed(generation):
                guard generation == state.generation else { return .none }
                state.isArmed = true
                return .none

            case .declineTapped:
                // The parent removes the offer.
                return .none

            case .startTapped:
                guard state.stage == .offered, state.isArmed else { return .none }
                guard preferences.allowsAct() else { return finish(&state, .notAllowed) }
                state.run = uuid()
                return look(&state)

            case let .looked(generation, result, elapsed):
                guard state.stage == .looking, generation == state.generation else { return .none }
                state.worked += elapsed
                switch result {
                case let .failure(end): return finish(&state, end)
                case let .success(look): return decide(&state, look)
                }

            case let .confirmTapped(generation):
                guard case let .confirming(step, _) = state.stage, step.generation == generation,
                      generation == state.generation, state.isArmed else { return .none }
                guard preferences.allowsAct() else { return finish(&state, .notAllowed) }
                return perform(&state, step)

            case let .previewEnded(generation):
                guard case let .previewing(step) = state.stage, step.generation == generation,
                      generation == state.generation, let look = state.last else { return .none }
                guard preferences.allowsAct() else { return finish(&state, .notAllowed) }
                // Turned off while the step was shown: this step asks after all.
                guard preferences.runsStepsUnattended(isVoiceOverOn: speaker.isVoiceOverOn) else {
                    return confirm(&state, step, [], look.observation)
                }
                return perform(&state, step)

            case let .continueTapped(generation):
                guard case let .handingOver(step, _) = state.stage, step.generation == generation, state.isArmed else { return .none }
                state.records.append(ScreenGuideActRecord(step: step, outcome: .leftToUser))
                return look(&state)

            case let .performed(generation, result, elapsed):
                guard case let .performing(step) = state.stage, step.generation == generation else { return .none }
                state.worked += elapsed
                return performed(&state, step, result)

            case let .targetMoved(generation):
                switch state.stage {
                case let .confirming(step, _), let .previewing(step):
                    return step.generation == generation ? look(&state) : .none
                default: return .none
                }

            case let .expired(generation):
                guard state.isWaiting, generation == state.generation else { return .none }
                return finish(&state, .expired)

            case let .outOfTime(generation):
                guard generation == state.generation else { return .none }
                switch state.stage {
                case .looking:
                    return finish(&state, state.remaining <= Self.lookLimit ? .timeLimit : .modelTimedOut)
                case let .performing(step):
                    // The app has not answered. The step may still take effect.
                    state.records.append(ScreenGuideActRecord(step: step, outcome: .unconfirmed))
                    return finish(&state, state.pendingEnd ?? .timeLimit)
                default: return .none
                }

            case .stopTapped:
                return stop(&state, .stopped)

            case let .interrupted(end):
                return stop(&state, end)
            }
        }
    }
}

extension ScreenGuideActFeature.State {
    var isWaiting: Bool {
        switch stage {
        case .confirming, .handingOver: true
        default: false
        }
    }
    var remaining: Duration { max(.zero, ScreenGuideActFeature.workLimit - worked) }
    /// Steps that were attempted. Those left to the user do not count.
    var attempts: Int { records.count { ![.leftToUser, .notDone].contains($0.outcome) } }
}
