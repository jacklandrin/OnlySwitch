import ComposableArchitecture
import Foundation

/// Opens or quits the one app the question names. Opening runs at once. Quitting asks first, unless ordinary steps run
/// without asking. Everything it shows comes from this Mac, never from the model.
@Reducer
public struct ScreenGuideAppFeature {
    /// An app can take its time to open, and macOS may ask before it does.
    static let workLimit: Duration = .seconds(20)

    public enum Stage: Equatable, Sendable {
        /// Nothing has happened yet.
        case matched([ScreenGuideApp])
        case choosing([ScreenGuideApp])
        case confirming(ScreenGuideApp)
        case running(ScreenGuideApp)
        case finished(ScreenGuideAppResult)
    }

    @ObservableState
    public struct State: Equatable, Sendable {
        public let operation: ScreenGuideAppRequest.Operation
        public var stage: Stage
        /// False for a moment after something to click appears, so an earlier click cannot answer it.
        public var isArmed = false
        /// The Mac was locked meanwhile, so the result is only shown.
        var isMuted = false
        /// Quitting asks, whatever the setting says.
        var needsHand = false

        public init(operation: ScreenGuideAppRequest.Operation, stage: Stage) { self.operation = operation; self.stage = stage }

        public var isRunning: Bool {
            switch stage {
            case .matched, .running: true
            case .choosing, .confirming, .finished: false
            }
        }
        /// There is a question for the user.
        var isWaiting: Bool {
            switch stage {
            case .choosing, .confirming: true
            case .matched, .running, .finished: false
            }
        }
    }

    @CasePathable
    public enum Action: Equatable, Sendable {
        case appeared
        case armed
        case chooseTapped(ScreenGuideApp.ID)
        case confirmTapped
        case declineTapped
        case performed(ScreenGuideAppOutcome)
        case outOfTime
        /// Sleep, the lock screen or a switch to another user.
        case interrupted
    }

    enum CancelID { case arm, work, limit, speech }

    @Dependency(\.continuousClock) var clock
    @Dependency(\.screenGuideApps) var apps
    @Dependency(\.screenGuidePreferences) var preferences
    @Dependency(\.screenGuideSpeaker) var speaker

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .appeared:
                switch state.stage {
                case let .matched(apps):
                    if apps.count == 1 { return proceed(&state, apps[0]) }
                    state.stage = .choosing(apps)
                    return arm(&state)
                // The offer comes back after a slip of the talk key.
                case .choosing, .confirming: return arm(&state)
                case let .finished(result): return speak(result, state)
                case .running: return .none
                }

            case .armed:
                state.isArmed = state.isWaiting
                return .none

            case let .chooseTapped(id):
                guard case let .choosing(apps) = state.stage, state.isArmed, let app = apps.first(where: { $0.id == id })
                else { return .none }
                return proceed(&state, app)

            case .confirmTapped:
                guard case let .confirming(app) = state.stage, state.isArmed else { return .none }
                return run(&state, app)

            case .declineTapped:
                // The parent removes the offer.
                return .none

            case let .performed(outcome):
                guard case let .running(app) = state.stage else { return .none }
                return .merge(.cancel(id: CancelID.limit), finish(&state, ScreenGuideAppResult(outcome, title: app.title)))

            case .outOfTime:
                guard case let .running(app) = state.stage else { return .none }
                let outcome: ScreenGuideAppOutcome = state.operation == .open ? .openUnconfirmed : .stillOpen
                return .merge(.cancel(id: CancelID.work), finish(&state, ScreenGuideAppResult(outcome, title: app.title)))

            case .interrupted:
                state.isMuted = true
                switch state.stage {
                case .matched, .choosing, .confirming:
                    return .merge(.cancel(id: CancelID.arm), finish(&state, ScreenGuideAppResult(.interrupted)))
                // The app has been asked already.
                case .running, .finished: return .cancel(id: CancelID.speech)
                }
            }
        }
    }

    /// What a request leads to, before anything is done.
    static func stage(for request: ScreenGuideAppRequest, question: String, among candidates: [ScreenGuideApp]) -> Stage {
        let matches = ScreenGuideAppResolver.matches(question: question, name: request.name, among: candidates)
        guard let first = matches.first else { return .finished(ScreenGuideAppResult(.notFound)) }
        guard request.operation == .quit else { return .matched(Array(matches.prefix(ScreenGuideAppResolver.limit))) }
        // Only now, so that another app never takes the place of the named one because that is not running.
        let running = matches.filter { $0.process != nil }
        guard !running.isEmpty else {
            return .finished(matches.count == 1 ? ScreenGuideAppResult(.notRunning, title: first.title) : ScreenGuideAppResult(.noneRunning))
        }
        let allowed = running.filter(\.canQuit)
        guard !allowed.isEmpty else { return .finished(ScreenGuideAppResult(.cannotQuit, title: running[0].title)) }
        return .matched(Array(allowed.prefix(ScreenGuideAppResolver.limit)))
    }

    private func proceed(_ state: inout State, _ app: ScreenGuideApp) -> Effect<Action> {
        if state.operation == .open || !state.needsHand && preferences.runsStepsUnattended(isVoiceOverOn: speaker.isVoiceOverOn) {
            return run(&state, app)
        }
        state.stage = .confirming(app)
        return arm(&state)
    }

    /// The only place that leads to the app. The stage changes first, so it is reached once at most.
    private func run(_ state: inout State, _ app: ScreenGuideApp) -> Effect<Action> {
        state.isArmed = false
        guard preferences.allowsAppControl() else {
            return .merge(.cancel(id: CancelID.arm), finish(&state, ScreenGuideAppResult(.turnedOff)))
        }
        state.stage = .running(app)
        return .merge(
            .cancel(id: CancelID.arm),
            .run { [apps, operation = state.operation] send in
                await send(.performed(operation == .open ? await apps.open(app) : await apps.quit(app)))
            }
            .cancellable(id: CancelID.work, cancelInFlight: true),
            .run { [clock] send in
                try await clock.sleep(for: Self.workLimit)
                await send(.outOfTime)
            }
            .cancellable(id: CancelID.limit, cancelInFlight: true)
        )
    }

    private func arm(_ state: inout State) -> Effect<Action> {
        state.isArmed = false
        return .run { [clock] send in
            try await clock.sleep(for: ScreenGuideFeature.armDelay)
            await send(.armed)
        }
        .cancellable(id: CancelID.arm, cancelInFlight: true)
    }

    private func finish(_ state: inout State, _ result: ScreenGuideAppResult) -> Effect<Action> {
        state.isArmed = false
        state.stage = .finished(result)
        return speak(result, state)
    }

    private func speak(_ result: ScreenGuideAppResult, _ state: State) -> Effect<Action> {
        guard !state.isMuted, preferences.speaksReplies(), !speaker.isVoiceOverOn() else { return .none }
        return .run { [speaker] _ in await speaker.speak(ScreenGuideAppReport.text(result)) }
            .cancellable(id: CancelID.speech, cancelInFlight: true)
    }
}
