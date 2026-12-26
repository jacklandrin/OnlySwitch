import ComposableArchitecture

@Reducer
public struct ScreenGuideSettingsFeature {
    @ObservableState
    public struct State: Equatable {
        public var captureScope: ScreenGuideScope = .window
        public var destination: ScreenGuideDestination?
        public var model: ScreenGuideModelChoice?
        /// Nil uses the model above.
        public var actModel: ScreenGuideModelChoice?
        /// Where `actModel` sends requests; nil without one.
        public var actDestination: ScreenGuideDestination?
        public var modelGroups: [ScreenGuideModelGroup] = []
        /// For either destination, so that an agreement for the Act model alone can be taken back too.
        public var hasConsent = false
        public var hasScreenRecording = false
        public var hasAccessibility = false
        public var microphone: ScreenGuideMicrophoneAccess = .undetermined
        public var speaksReplies = false
        public var allowsOpenListening = false
        /// The explanation is on screen; nothing is turned on yet.
        public var isExplainingOpenListening = false
        public var allowsSwitchControl = false
        public var allowsAppControl = false
        public var allowsAct = false
        /// The explanation is on screen; nothing is turned on yet.
        public var isExplainingAct = false
        public var actsWithoutConfirming = false
        /// As above, for steps without a confirmation.
        public var isExplainingUnattended = false
        /// Orca is installed. Without it there is nothing to turn on.
        public var hasOrca = false
        public var allowsDelegate = false
        /// The explanation is on screen; nothing is turned on yet.
        public var isExplainingDelegate = false
        /// Nil follows the app language.
        public var speechLocale: String?
        public var speechLocales: [String] = []
        /// Includes a stored choice this Mac does not support, for example from a backup, so the picker can show it.
        public var speechLocaleChoices: [String] {
            guard let speechLocale, !speechLocales.contains(speechLocale) else { return speechLocales }
            return (speechLocales + [speechLocale]).sorted()
        }

        public init() {}
    }

    public enum Action: BindableAction, Equatable {
        case binding(BindingAction<State>)
        case refresh
        case loadModels
        case modelsLoaded([ScreenGuideModelGroup])
        case modelSelected(ScreenGuideModelChoice)
        case actModelSelected(ScreenGuideModelChoice?)
        case allowScreenRecordingTapped
        case allowAccessibilityTapped
        case resetConsentTapped
        case microphoneTapped
        case openListeningToggled(Bool)
        case openListeningConfirmed
        case actToggled(Bool)
        case actConfirmed
        case unattendedToggled(Bool)
        case unattendedConfirmed
        case speechLocalesLoaded([String])
        case delegateToggled(Bool)
        case delegateConfirmed
        case orcaFound(Bool)
    }

    @Dependency(\.screenGuideModel) var model
    @Dependency(\.screenGuideScreen) var screen
    @Dependency(\.screenGuidePreferences) var preferences
    @Dependency(\.screenGuideVoice) var voice
    @Dependency(\.screenGuideDelegate) var delegate

    public init() {}

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.captureScope):
                preferences.setScope(state.captureScope)
                return .none
            case .binding(\.speaksReplies):
                preferences.setSpeaksReplies(state.speaksReplies)
                return .none
            case .binding(\.allowsSwitchControl):
                preferences.setAllowsSwitchControl(state.allowsSwitchControl)
                return .none
            case .binding(\.allowsAppControl):
                preferences.setAllowsAppControl(state.allowsAppControl)
                return .none
            case let .openListeningToggled(isOn):
                if isOn { state.isExplainingOpenListening = true; return .none }
                preferences.setAllowsOpenListening(false)
                state.allowsOpenListening = false
                return .none
            case .openListeningConfirmed:
                state.isExplainingOpenListening = false
                preferences.setAllowsOpenListening(true)
                state.allowsOpenListening = true
                return .none
            case let .delegateToggled(isOn):
                if isOn { state.isExplainingDelegate = true; return .none }
                delegate.setIsOn(false)
                state.allowsDelegate = false
                return .none
            case .delegateConfirmed:
                state.isExplainingDelegate = false
                delegate.setIsOn(true)
                state.allowsDelegate = true
                return .none
            case let .orcaFound(hasOrca):
                state.hasOrca = hasOrca
                return .none
            case let .actToggled(isOn):
                if isOn { state.isExplainingAct = true; return .none }
                endUnattended(&state)
                preferences.setAllowsAct(false)
                state.allowsAct = false
                return .none
            case .actConfirmed:
                state.isExplainingAct = false
                endUnattended(&state)
                preferences.setAllowsAct(true)
                state.allowsAct = true
                guard !screen.hasAccessibility() else { return .none }
                return .run { [screen] send in
                    await screen.requestAccessibility()
                    await send(.refresh)
                }
            case let .unattendedToggled(isOn):
                if isOn { state.isExplainingUnattended = state.allowsAct } else { endUnattended(&state) }
                return .none
            case .unattendedConfirmed:
                state.isExplainingUnattended = false
                guard preferences.allowsAct() else { return .none }
                preferences.setActsWithoutConfirming(true)
                state.actsWithoutConfirming = true
                return .none
            case .binding(\.speechLocale):
                preferences.setSpeechLocale(state.speechLocale)
                return .none
            case .binding:
                return .none
            case .refresh:
                state.captureScope = preferences.scope()
                readModel(&state)
                state.hasScreenRecording = screen.hasScreenRecording()
                state.hasAccessibility = screen.hasAccessibility()
                state.microphone = voice.microphone()
                state.speaksReplies = preferences.speaksReplies()
                state.allowsSwitchControl = preferences.allowsSwitchControl()
                state.allowsAppControl = preferences.allowsAppControl()
                state.allowsAct = preferences.allowsAct()
                state.actsWithoutConfirming = state.allowsAct && preferences.actsWithoutConfirming()
                state.speechLocale = preferences.speechLocale()
                state.allowsOpenListening = preferences.allowsOpenListening()
                state.allowsDelegate = delegate.isOn()
                return .merge(
                    .run { [voice] send in await send(.speechLocalesLoaded(await voice.supportedLocales())) },
                    .run { [delegate, known = state.hasOrca] send in
                        let hasOrca = await delegate.isAvailable()
                        if hasOrca != known { await send(.orcaFound(hasOrca)) }
                    }
                )
            case .loadModels:
                return .run { [model] send in await send(.modelsLoaded(await model.available())) }
            case let .modelsLoaded(groups):
                state.modelGroups = groups
                return .none
            case let .modelSelected(choice):
                model.select(choice)
                readModel(&state)
                return .none
            case let .actModelSelected(choice):
                preferences.setActModel(choice)
                readModel(&state)
                return .none
            case let .speechLocalesLoaded(locales):
                state.speechLocales = locales
                return .none
            case .microphoneTapped:
                // Once refused, macOS does not ask again.
                return .run { [voice, access = state.microphone] send in
                    if access == .undetermined { await voice.requestMicrophone() } else { await voice.openMicrophoneSettings() }
                    await send(.refresh)
                }
            case .allowScreenRecordingTapped:
                return .run { [screen] send in
                    await screen.requestScreenRecording()
                    await screen.openScreenRecordingSettings()
                    await send(.refresh)
                }
            case .allowAccessibilityTapped:
                return .run { [screen] send in
                    await screen.requestAccessibility()
                    await send(.refresh)
                }
            case .resetConsentTapped:
                preferences.resetConsent()
                state.hasConsent = false
                return .none
            }
        }
    }

    /// Turning Act off, or on again, never leaves this on.
    private func endUnattended(_ state: inout State) {
        preferences.setActsWithoutConfirming(false)
        state.actsWithoutConfirming = false
    }

    private func readModel(_ state: inout State) {
        state.model = model.selected()
        state.destination = model.destination()
        state.actModel = preferences.actModel()
        state.actDestination = state.actModel.flatMap { model.destinationOf($0) }
        state.hasConsent = [state.destination, state.actDestination].contains { destination in
            destination.map { preferences.hasConsent($0.id) } ?? false
        }
    }
}
