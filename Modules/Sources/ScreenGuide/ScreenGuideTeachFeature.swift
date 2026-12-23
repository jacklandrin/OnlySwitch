import ComposableArchitecture
import CoreGraphics
import Foundation

/// One lesson: look once, point at one step, wait on this Mac until the user has done something, look again.
/// It reads and points. Every click and every key is the user's.
@Reducer
public struct ScreenGuideTeachFeature {
    static let maximumSteps = 12
    static let maximumLooks = 20
    /// The same step for the same screen, this many times in a row, helps nobody.
    static let maximumRepeats = 3
    /// Local models may need to load first.
    static let lookLimit: Duration = .seconds(120)
    /// For one step, or for one pause.
    static let waitLimit: Duration = .seconds(300)
    static let totalLimit: Duration = .seconds(1800)

    public enum Stage: Equatable, Sendable {
        case offered
        case looking
        case showing(ScreenGuideTeachStep)
        case paused(ScreenGuideTeachPause)
        case finished(ScreenGuideTeachEnd)
    }

    @ObservableState
    public struct State: Equatable {
        /// The user's question, word for word.
        public let goal: String
        public var stage: Stage = .offered
        /// False for a moment after the offer appears, so an earlier click cannot start it.
        public var isArmed = false
        /// The latest step. It stays on screen during a pause.
        public var step: ScreenGuideTeachStep?
        /// How many times in a row the latest step was shown.
        public var repeats = 0
        /// The instructions so far, without repetitions.
        public var steps: [String] = []
        /// Global top-left coordinates.
        public var highlight: CGRect?
        /// Counts looks and identifies the current one and its step.
        public var generation = 0
        /// The provider and host that the lesson began with.
        var destinationID: String?

        public init(goal: String) { self.goal = goal }

        public var isRunning: Bool {
            switch stage {
            case .offered, .finished: false
            default: true
            }
        }
        var isWaiting: Bool {
            switch stage {
            case .showing, .paused: true
            default: false
            }
        }
    }

    @CasePathable
    public enum Action: Equatable, Sendable {
        case appeared
        case armed
        case declineTapped
        case startTapped
        case looked(Int, ScreenGuideTeachLook)
        case outOfTime(Int)
        /// The user has probably done the step.
        case changed(Int)
        case moved(Int, CGRect?)
        case pauseNeeded(Int, ScreenGuideTeachPause)
        case nextTapped(Int)
        case expired(Int)
        case timeIsUp
        case stopTapped
    }

    enum CancelID: CaseIterable { case arm, look, watch, wait, total, speech }

    @Dependency(\.continuousClock) var clock
    @Dependency(\.screenGuideTeach) var teach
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
                return after(ScreenGuideFeature.armDelay, .armed, id: .arm)

            case .armed:
                state.isArmed = true
                return .none

            case .declineTapped:
                // The parent removes the offer.
                return .none

            case .startTapped:
                guard state.stage == .offered, state.isArmed else { return .none }
                state.destinationID = model.destination()?.id
                return .merge(look(&state), after(Self.totalLimit, .timeIsUp, id: .total))

            case let .looked(generation, look):
                guard state.stage == .looking, generation == state.generation else { return .none }
                switch look {
                case let .step(step): return show(&state, step)
                case let .pause(pause): return self.pause(&state, pause)
                case let .end(end): return finish(&state, end)
                }

            case let .outOfTime(generation):
                guard state.stage == .looking, generation == state.generation else { return .none }
                return pause(&state, .failed(.timedOut))

            case let .changed(generation), let .nextTapped(generation):
                guard state.isWaiting, generation == state.generation else { return .none }
                return look(&state)

            case let .moved(generation, highlight):
                guard case .showing = state.stage, generation == state.generation else { return .none }
                state.highlight = highlight
                return .none

            case let .pauseNeeded(generation, pause):
                guard case .showing = state.stage, generation == state.generation else { return .none }
                return self.pause(&state, pause)

            case let .expired(generation):
                guard state.isWaiting, generation == state.generation else { return .none }
                return finish(&state, .expired)

            case .timeIsUp:
                return state.isRunning ? finish(&state, .timeLimit) : .none

            case .stopTapped:
                return state.isRunning ? finish(&state, .stopped) : .none
            }
        }
    }
}
