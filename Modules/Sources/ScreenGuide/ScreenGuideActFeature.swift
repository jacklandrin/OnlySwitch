import ComposableArchitecture
import CoreGraphics
import Foundation

/// One run: look, take the steps of the model's reply one by one while it arrives, then look again. Each step waits for
/// the user or is shown for a moment, and is checked again before and after acting.
@Reducer
public struct ScreenGuideActFeature {
    /// This and the next limits are counted anew from the user's latest message.
    static let maximumSteps = 40
    /// Looks that lead to no step, for example after the window moved, are limited too.
    static let maximumLooks = 50
    static let maximumStepsPerReply = 5
    static let maximumBadReplies = 5
    /// Time spent looking, thinking and acting. Waiting for the user is not counted.
    static let workLimit: Duration = .seconds(900)
    /// The time for the model's first text. Local models may need to load first.
    static let lookLimit: Duration = .seconds(120)
    /// A press can turn into a click, which waits until the pointer rests.
    static let performLimit: Duration = .seconds(30)
    /// Drawing takes its time.
    static let pointerLimit: Duration = .seconds(120)
    static let confirmationLimit: Duration = .seconds(60)
    static let handOverLimit: Duration = .seconds(300)
    static let watchInterval: Duration = .milliseconds(500)
    /// How long a step that runs by itself is shown, until one preview of the run has ended.
    static let previewTime: Duration = .milliseconds(1500)
    /// The same for every later step, also of later replies: the user has watched one.
    static let followingPreviewTime: Duration = .milliseconds(400)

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
        var observation: ScreenGuideObservation
        /// How many times in a row nothing had changed.
        var unchanged: Int
        /// A picture was sent with this look.
        var hasPicture = false
        /// The model asked for that picture.
        var wasAsked = false
        /// False for the one that stands in where a run begins without looking. Nothing is compared with it.
        var wasRead = true
    }

    /// One complete line of a reply, checked against its observation.
    public struct Proposal: Equatable, Sendable {
        var index: Int
        var decision: ScreenGuideStepDecision
        /// The model's words.
        var reason: String
    }

    public enum ReplyEnd: Equatable, Sendable {
        case complete(wantsPicture: Bool)
        /// Nothing from the bad line on is used.
        case badLine
        case failed(ScreenGuideActEnd)
    }

    /// Times the wait for the model. Nothing is drawn from it, so any two count as equal.
    struct Stopwatch: Equatable, Sendable {
        var elapsed: @Sendable () -> Duration

        static func == (left: Self, right: Self) -> Bool { true }
    }

    @ObservableState
    public struct State: Equatable {
        /// The app the run is in now.
        public internal(set) var context: ScreenGuideContext
        /// False while that app cannot be operated: a denied one, OnlySwitch itself, or one without a window.
        var hasApp = true
        /// The app the reply to the question says has to be opened first.
        var startApp: String?
        /// A preview of this run has ended.
        var hasShownStep = false
        /// The user's words, oldest first: the question, then what was said during the run. Never empty.
        public internal(set) var messages: [String]
        public var goal: String { messages[0] }
        /// The user is speaking or typing, so no new step starts.
        public internal(set) var isHolding = false
        /// The run starts by itself, and ordinary steps go without asking where the app in front allows it.
        public let isUnattended: Bool
        public var stage: Stage = .offered
        /// False for a moment after something to confirm appears, so an earlier click cannot confirm it.
        public var isArmed = false
        public var records: [ScreenGuideActRecord] = []
        /// The model's explanation of the current step. Shown as the model's words only.
        public var reason = ""
        /// Counts looks and identifies the current one and its steps.
        public var generation = 0
        var run: UUID?
        var worked: Duration = .zero
        var last: Look?
        /// The steps of the current reply that wait their turn.
        var waiting: [Proposal] = []
        /// Nil while the reply is still arriving.
        var replyEnd: ReplyEnd?
        /// Replies with a bad line, in the whole run and since the last good one.
        var badReplies = 0
        var badRepliesInARow = 0
        /// Begins anew with every message.
        var circles = ScreenGuideActCircles()
        var eraser = ScreenGuideActEraser()
        /// Apps that were not found or are not allowed, in the whole run.
        var appFailures = 0
        /// Where the records and looks since the latest message begin.
        var budgetStart = 0
        var looksAtMessage = 0
        var wantsPicture = false
        /// The model's service turned the request down for now, and it is made again after a pause.
        public internal(set) var isModelBusy = false
        /// How often the model asked for a picture, by app. From the second time on, that app's controls say too little, and
        /// asking each time would double every look.
        var pictureRequests: [Int32: Int] = [:]
        /// How many messages there were when the step in hand was taken.
        var stepMessage = 1
        /// The user said something while a step was under way, so the run looks again afterwards.
        var isSuperseded = false
        /// The offer was turned down for good, for example because the Mac was locked.
        var mayStartItself = true
        /// The open microphone heard a message of this run or its question. Whoever spoke, no app quits without a yes then.
        var quitsByHand = false
        /// The talk key went down over the offer, which holds its own start back until it is shown anew.
        var isTalkedOver = false
        /// What became of the current reply, for the log. Nil once it has been logged.
        var summary: ScreenGuideActReplySummary?
        /// Running while nothing is in hand and the model is being waited for.
        var waitingSince: Stopwatch?
        /// Why the run ends once the call that is under way has returned.
        var pendingEnd: ScreenGuideActEnd?
        /// The provider and host the latest look was sent to.
        var destinationID: String?
        /// The one that was asked the first message.
        var askedID: String?
        /// Set where this run takes up one that had ended.
        var earlier: ScreenGuideActEarlier?
        /// The Mac was locked, so the next question must not take this run up.
        var isForgotten = false

        public init(context: ScreenGuideContext, goal: String, isUnattended: Bool = false) {
            self.context = context; messages = [goal]; self.isUnattended = isUnattended
        }

        public var isStopping: Bool { pendingEnd != nil }
        /// An offer that needs no click, unless the user is speaking.
        var startsUnasked: Bool { stage == .offered && isUnattended && mayStartItself }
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
        /// Nil for the offer.
        case armed(ScreenGuideStep.ID?)
        case declineTapped
        case startTapped
        /// The window was read and the model is asked next. Durations are the time since the look began.
        case observed(Int, Look, Duration)
        case proposed(Int, Proposal, Duration)
        case replied(Int, ReplyEnd, Duration)
        case modelSilent(Int)
        case modelBusy(Int)
        /// Carries the step the button was drawn for.
        case confirmTapped(ScreenGuideStep.ID)
        case continueTapped(ScreenGuideStep.ID)
        /// The user said yes to the step that was shown when the talk key went down.
        case agreed(ScreenGuideStep.ID)
        case previewEnded(ScreenGuideStep.ID)
        case performed(ScreenGuideStep.ID, ScreenGuideStepResult, Duration)
        case targetMoved(ScreenGuideStep.ID)
        case expired(ScreenGuideStep.ID)
        /// The app did not answer a step.
        case outOfTime(ScreenGuideStep.ID)
        case stopTapped
        /// A finished message of the user, typed or spoken.
        case heard(String)
        /// The user began or stopped speaking or typing.
        case holding(Bool)
        /// Another app, or with nil another Space, came to the front.
        case frontChanged(Int32?)
        case interrupted(ScreenGuideActEnd)
    }

    /// The model request with its watcher, and the step in hand, end independently of each other.
    enum CancelID { case request, step, hold, speech }

    @Dependency(\.continuousClock) var clock
    @Dependency(\.uuid) var uuid
    @Dependency(\.screenGuideAct) var act
    @Dependency(\.screenGuideApps) var apps
    @Dependency(\.screenGuideMemory) var memory
    @Dependency(\.screenGuideDelegate) var delegate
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
                state.isTalkedOver = false
                return arm()

            case let .armed(id):
                guard id == state.step?.id, id == nil ? state.stage == .offered : state.isWaiting else { return .none }
                state.isArmed = true
                // Where ordinary steps run without asking, so does the run.
                let startsByItself = id == nil && state.startsUnasked && !state.isTalkedOver
                return startsByItself ? .send(.startTapped) : .none

            case .declineTapped:
                // The parent removes the offer.
                return .none

            case .startTapped:
                guard state.stage == .offered, state.isArmed else { return .none }
                guard preferences.allowsAct() else { return finish(&state, .notAllowed) }
                state.run = uuid()
                return begin(&state)

            case let .observed(generation, look, _):
                guard state.isReading(generation), state.stage == .looking else { return .none }
                if state.records.last?.step.generation == generation - 1 {
                    state.records = ScreenGuideActBatch.settled(state.records, unchanged: look.unchanged)
                }
                state.last = look
                state.eraser.look(at: look.observation, after: state.records, message: state.messages.count)
                state.isModelBusy = false
                if look.wasAsked { state.pictureRequests[state.context.pid, default: 0] += 1 }
                state.hasApp = look.observation.hasApp
                state.summary?.hasPicture = look.hasPicture
                state.summary?.controls = look.observation.elements.count
                return .none

            case let .proposed(generation, proposal, _):
                guard state.isReading(generation) else { return .none }
                state.isModelBusy = false
                state.waiting.append(proposal)
                state.summary?.steps += 1
                // Otherwise a step is in hand, and this one waits.
                return state.stage == .looking ? next(&state) : .none

            case let .replied(generation, end, _):
                guard state.isReading(generation) else { return .none }
                state.replyEnd = end
                if case .complete(wantsPicture: true) = end { state.pictureRequests[state.context.pid, default: 0] += 1; state.wantsPicture = true }
                return state.stage == .looking ? next(&state) : .none

            case let .modelSilent(generation):
                guard state.isReading(generation) else { return .none }
                // What is complete still runs.
                state.replyEnd = .failed(state.remaining <= Self.lookLimit ? .timeLimit : .modelTimedOut)
                return .merge(.cancel(id: CancelID.request), state.stage == .looking ? next(&state) : .none)

            case let .modelBusy(generation):
                guard state.isReading(generation) else { return .none }
                state.isModelBusy = true
                return .none

            case let .confirmTapped(id):
                guard let step = state.confirmedStep, state.isCurrent(id, step), state.isArmed, !state.isHolding
                else { return .none }
                ScreenGuideActLog.answered(.button)
                guard preferences.allowsAct() else { return finish(&state, .notAllowed) }
                return perform(&state, step)

            case let .previewEnded(id):
                guard case let .previewing(step) = state.stage, state.isCurrent(id, step), !state.isHolding, let look = state.last
                else { return .none }
                state.hasShownStep = true
                guard preferences.allowsAct() else { return finish(&state, .notAllowed) }
                // Turned off while the step was shown: this step asks after all.
                guard !state.needsHand(step), preferences.runsStepsUnattended(isVoiceOverOn: speaker.isVoiceOverOn) else {
                    let effect = confirm(&state, step, [], look.observation)
                    ScreenGuideActLog.waits(state.stage)
                    return effect
                }
                return perform(&state, step)

            case let .continueTapped(id):
                guard case let .handingOver(step, _) = state.stage, state.isCurrent(id, step), state.isArmed, !state.isHolding
                else { return .none }
                ScreenGuideActLog.answered(.button)
                state.record(step, .leftToUser)
                return look(&state)

            case let .agreed(id):
                return agreed(&state, id)

            case let .performed(id, result, elapsed):
                guard case let .performing(step) = state.stage, state.isCurrent(id, step) else { return .none }
                state.worked += elapsed
                return performed(&state, step, result)

            case let .targetMoved(id):
                switch state.stage {
                case let .confirming(step, _), let .previewing(step):
                    guard state.isCurrent(id, step) else { return .none }
                    state.summary?.end = .moved
                    if state.isWaiting { ScreenGuideActLog.answered(.moved) }
                    return look(&state)
                default: return .none
                }

            case let .expired(id):
                guard state.isWaiting, let step = state.step, state.isCurrent(id, step) else { return .none }
                return finish(&state, .expired)

            case let .outOfTime(id):
                guard case let .performing(step) = state.stage, state.isCurrent(id, step) else { return .none }
                // The app has not answered. The step may still take effect.
                state.record(step, .unconfirmed, wasAnswered: false)
                return finish(&state, state.pendingEnd ?? .timeLimit)

            case .stopTapped:
                return stop(&state, .stopped)

            case let .heard(message):
                return heard(&state, message)

            case let .holding(isHolding):
                return hold(&state, isHolding)

            case let .frontChanged(pid):
                return frontChanged(&state, to: pid)

            case let .interrupted(end):
                return stop(&state, end)
            }
        }
    }
}

extension ScreenGuideActFeature.State {
    /// The step that is shown or under way.
    var step: ScreenGuideStep? {
        switch stage {
        case let .confirming(step, _), let .previewing(step), let .handingOver(step, _), let .performing(step): step
        case .offered, .looking, .finished: nil
        }
    }
    /// The step that waits for the confirmation, with what the user is told about it.
    var confirmedStep: ScreenGuideStep? {
        guard case .confirming(var step, let warnings) = stage else { return nil }
        step.confirmed = Set(warnings.filter(\.isSerious))
        return step
    }
    func isCurrent(_ id: ScreenGuideStep.ID, _ step: ScreenGuideStep) -> Bool { step.id == id && id.generation == generation }
    /// Whether the reply to this look is still wanted.
    func isReading(_ generation: Int) -> Bool {
        generation == self.generation && isRunning && pendingEnd == nil && replyEnd == nil && run != nil
    }
    var isWaiting: Bool {
        switch stage {
        case .confirming, .handingOver: true
        default: false
        }
    }
    /// This step waits for a yes, also where ordinary steps run without asking.
    func needsHand(_ step: ScreenGuideStep) -> Bool {
        if case .quitApp = step.operation { quitsByHand } else { false }
    }
    var remaining: Duration { max(.zero, ScreenGuideActFeature.workLimit - worked) }
    /// Steps that were attempted since the latest message. Those left to the user do not count.
    var attempts: Int { records.dropFirst(budgetStart).count { ![.leftToUser, .notDone].contains($0.outcome) } }
    /// The same, in full, but only for the latest message: doing once more what was asked for before is not going round in
    /// circles.
    var attempted: [ScreenGuideActRecord] {
        records.filter { ![.leftToUser, .notDone].contains($0.outcome) && $0.message == messages.count }
    }
    var looks: Int { generation - looksAtMessage }

    mutating func record(_ step: ScreenGuideStep, _ outcome: ScreenGuideStepOutcome, wasAnswered: Bool = true) {
        records.append(ScreenGuideActRecord(step: step, outcome: outcome, wasAnswered: wasAnswered, message: stepMessage))
    }

    /// Forgets the steps of the current reply that have not started.
    mutating func dropReply() {
        waiting = []
        replyEnd = nil
    }

    mutating func stopWaiting() {
        worked += waitingSince?.elapsed() ?? .zero
        waitingSince = nil
    }
}
