import ComposableArchitecture

@Reducer
public struct ScreenGuideSettingsFeature {
    @ObservableState
    public struct State: Equatable {
        public var captureScope: ScreenGuideScope = .window
        public var destination: ScreenGuideDestination?
        public var model: ScreenGuideModelChoice?
        public var modelGroups: [ScreenGuideModelGroup] = []
        public var hasConsent = false
        public var hasScreenRecording = false
        public var hasAccessibility = false
        public var microphone: ScreenGuideMicrophoneAccess = .undetermined
        public var speaksReplies = false
        public var allowsSwitchControl = false
        public var allowsAct = false
        /// The explanation is on screen; nothing is turned on yet.
        public var isExplainingAct = false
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
        case allowScreenRecordingTapped
        case allowAccessibilityTapped
        case resetConsentTapped
        case microphoneTapped
        case actToggled(Bool)
        case actConfirmed
        case speechLocalesLoaded([String])
    }

    @Dependency(\.screenGuideModel) var model
    @Dependency(\.screenGuideScreen) var screen
    @Dependency(\.screenGuidePreferences) var preferences
    @Dependency(\.screenGuideVoice) var voice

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
            case let .actToggled(isOn):
                if isOn { state.isExplainingAct = true; return .none }
                preferences.setAllowsAct(false)
                state.allowsAct = false
                return .none
            case .actConfirmed:
                state.isExplainingAct = false
                preferences.setAllowsAct(true)
                state.allowsAct = true
                guard !screen.hasAccessibility() else { return .none }
                return .run { [screen] send in
                    await screen.requestAccessibility()
                    await send(.refresh)
                }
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
                state.allowsAct = preferences.allowsAct()
                state.speechLocale = preferences.speechLocale()
                return .run { [voice] send in await send(.speechLocalesLoaded(await voice.supportedLocales())) }
            case .loadModels:
                return .run { [model] send in await send(.modelsLoaded(await model.available())) }
            case let .modelsLoaded(groups):
                state.modelGroups = groups
                return .none
            case let .modelSelected(choice):
                model.select(choice)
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

    private func readModel(_ state: inout State) {
        state.model = model.selected()
        state.destination = model.destination()
        state.hasConsent = state.destination.map { preferences.hasConsent($0.id) } ?? false
    }
}
