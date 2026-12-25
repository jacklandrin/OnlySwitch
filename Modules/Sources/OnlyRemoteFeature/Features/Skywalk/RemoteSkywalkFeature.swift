import ComposableArchitecture
import Foundation
import RemoteCore

/// The hold-to-talk button for Skywalk, and the way to turn it on.
@Reducer
struct RemoteSkywalkFeature {
    /// OnlyRemote Plus, as far as it is known.
    enum Access: Equatable, Sendable { case unresolved, free, plus }

    @ObservableState
    struct State: Equatable {
        enum Phase: Equatable, Sendable { case idle, listening, transcribing }
        /// What "turn on" waits for.
        enum PendingEnable: Equatable, Sendable { case access, paywall }

        /// False in Review Demo: no button, no guide, no setting.
        var isAvailable = true
        var access: Access = .unresolved
        var phase: Phase = .idle
        var utteranceID: UUID?
        /// Audio is arriving; anything said before this is lost.
        var isRecording = false
        var isHeldLongEnough = false
        var isCancelArmed = false
        var notice: RemoteSkywalkNotice?
        var pendingEnable: PendingEnable?
        @Presents var alert: AlertState<Action.Alert>?
        /// The user's choice. Kept when the subscription ends.
        @Shared(.appStorage("onlyremoteShowsSkywalkButton")) var showsButton = false
        @Shared(.appStorage("onlyremoteDidSeeSkywalkGuide")) var didSeeGuide = false

        var isButtonShown: Bool { isAvailable && showsButton }
    }

    enum Action: Equatable {
        @CasePathable enum Alert: Equatable { case openSettingsTapped }
        enum Delegate: Equatable { case plusRequired }

        case toggleChanged(Bool)
        case guideTurnOnTapped
        case guideDismissed
        case accessChanged(Access)
        /// The paywall is gone from the screen, whoever opened it.
        case paywallDidDismiss
        case permissionResponse(Bool)
        case pressed
        case released
        /// The finger moved away from the button or back.
        case slidAway(Bool)
        /// The gesture was lost, or something covers the button.
        case cancelled
        /// VoiceOver, Voice Control and Switch Control cannot hold.
        case accessibilityActivated
        case heldLongEnough(UUID)
        case maximumReached(UUID)
        case recordingStarted(UUID)
        case failed(UUID, RemoteSkywalkNotice)
        case statusReceived(RemoteSkywalkVoiceStatus)
        case responseTimedOut(UUID)
        case connectionLost
        case leftForeground
        case noticeExpired
        case alert(PresentationAction<Alert>)
        case delegate(Delegate)
    }

    static let minimumHold: Duration = .milliseconds(300)
    /// People release while finishing the last word.
    static let tail: Duration = .milliseconds(250)
    /// Longer than the Mac's own limit for the last words, 10 seconds.
    static let responseTimeout: Duration = .seconds(15)
    static let noticeDuration: Duration = .seconds(4)
    enum CancelID { case utterance, hold, tail, response, notice }

    @Dependency(\.remoteConnection) var connection
    @Dependency(\.remoteMicrophone) var microphone
    @Dependency(\.remoteSystemSettings) var systemSettings
    @Dependency(\.continuousClock) var clock
    @Dependency(\.uuid) var uuid

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .toggleChanged(true):
                return enable(&state)

            case .toggleChanged(false):
                state.pendingEnable = nil
                state.$showsButton.withLock { $0 = false }
                return cancelRecording(&state)

            case .guideTurnOnTapped:
                state.$didSeeGuide.withLock { $0 = true }
                return enable(&state)

            case .guideDismissed:
                state.$didSeeGuide.withLock { $0 = true }
                return .none

            case let .accessChanged(access):
                state.access = access
                if state.pendingEnable == .access, access != .unresolved {
                    state.pendingEnable = nil
                    return enable(&state)
                }
                return access == .free ? cancelRecording(&state) : .none

            case .paywallDidDismiss:
                guard state.pendingEnable == .paywall else { return .none }
                state.pendingEnable = nil
                return state.access == .plus ? enable(&state) : .none

            case let .permissionResponse(isGranted):
                // Also without permission: the wish is kept, and the button leads to Settings.
                state.$didSeeGuide.withLock { $0 = true }
                state.$showsButton.withLock { $0 = true }
                if !isGranted { state.alert = .microphoneDenied }
                return .none

            case .alert(.presented(.openSettingsTapped)):
                return .run { [systemSettings] _ in await systemSettings.openAppSettings() }

            case .noticeExpired:
                state.notice = nil
                return .none

            case .alert, .delegate:
                return .none

            default:
                return reduceRecording(&state, action)
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }

    /// Plus first, then the microphone. Nothing is recorded here.
    private func enable(_ state: inout State) -> Effect<Action> {
        guard state.isAvailable, !state.showsButton else { return .none }
        switch state.access {
        case .unresolved:
            state.pendingEnable = .access
            return .none
        case .free:
            state.pendingEnable = .paywall
            return .send(.delegate(.plusRequired))
        case .plus:
            return requestPermission()
        }
    }

    func requestPermission() -> Effect<Action> {
        .run { [microphone] send in await send(.permissionResponse(await microphone.requestPermission())) }
    }
}

extension AlertState where Action == RemoteSkywalkFeature.Action.Alert {
    static var microphoneDenied: Self {
        AlertState {
            TextState("Microphone Access Is Off")
        } actions: {
            ButtonState(action: .openSettingsTapped) { TextState("Open Settings") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState("Allow microphone access for OnlyRemote in Settings to talk to Skywalk.")
        }
    }
}
