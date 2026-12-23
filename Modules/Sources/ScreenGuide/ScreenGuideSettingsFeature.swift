import ComposableArchitecture

@Reducer
public struct ScreenGuideSettingsFeature {
    @ObservableState
    public struct State: Equatable {
        public var captureScope: ScreenGuideScope = .window
        public var destination: ScreenGuideDestination?
        public var hasConsent = false
        public var hasScreenRecording = false
        public var hasAccessibility = false

        public init() {}
    }

    public enum Action: BindableAction, Equatable {
        case binding(BindingAction<State>)
        case refresh
        case allowScreenRecordingTapped
        case allowAccessibilityTapped
        case resetConsentTapped
    }

    @Dependency(\.screenGuideModel) var model
    @Dependency(\.screenGuideScreen) var screen
    @Dependency(\.screenGuidePreferences) var preferences

    public init() {}

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.captureScope):
                preferences.setScope(state.captureScope)
                return .none
            case .binding:
                return .none
            case .refresh:
                state.captureScope = preferences.scope()
                state.destination = model.destination()
                state.hasConsent = state.destination.map { preferences.hasConsent($0.id) } ?? false
                state.hasScreenRecording = screen.hasScreenRecording()
                state.hasAccessibility = screen.hasAccessibility()
                return .none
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
}
