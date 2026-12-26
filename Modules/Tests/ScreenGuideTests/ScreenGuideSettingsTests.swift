import ComposableArchitecture
import Testing
@testable import ScreenGuide

@MainActor
struct ScreenGuideSettingsTests {
    private nonisolated static let destination = ScreenGuideDestination(id: "claude", displayName: "Claude")

    @Test func settingsReflectPermissionsAndSaveChanges() async {
        let consent = LockIsolated(true), saved = LockIsolated<[String]>([])
        let store = TestStore(initialState: ScreenGuideSettingsFeature.State()) { ScreenGuideSettingsFeature() } withDependencies: {
            $0.screenGuideModel.destination = { Self.destination }
            $0.screenGuideModel.destinationOf = ModelFixture.destination
            $0.screenGuideModel.selected = { nil }
            $0.screenGuidePreferences.scope = { .display }
            $0.screenGuidePreferences.hasConsent = { _ in consent.value }
            $0.screenGuidePreferences.resetConsent = { consent.setValue(false) }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { true }
            $0.screenGuidePreferences.allowsAppControl = { true }
            $0.screenGuidePreferences.allowsAct = { false }
            $0.screenGuidePreferences.actModel = { ModelFixture.luna }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuidePreferences.allowsOpenListening = { true }
            $0.screenGuidePreferences.setSpeaksReplies = { value in saved.withValue { $0.append("speak \(value)") } }
            $0.screenGuidePreferences.setAllowsSwitchControl = { value in saved.withValue { $0.append("switch \(value)") } }
            $0.screenGuidePreferences.setAllowsAppControl = { value in saved.withValue { $0.append("apps \(value)") } }
            $0.screenGuidePreferences.setSpeechLocale = { value in saved.withValue { $0.append("locale \(value ?? "app")") } }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.hasAccessibility = { false }
            $0.screenGuideVoice.microphone = { .allowed }
            $0.screenGuideVoice.supportedLocales = { ["en-US"] }
        }
        await store.send(.refresh) {
            $0.captureScope = .display
            $0.actModel = ModelFixture.luna
            $0.actDestination = ModelFixture.destination(ModelFixture.luna)
            $0.destination = Self.destination
            $0.hasConsent = true
            $0.hasScreenRecording = true
            $0.microphone = .allowed
            $0.allowsSwitchControl = true
            $0.allowsAppControl = true
            $0.allowsOpenListening = true
        }
        await store.receive(\.speechLocalesLoaded) { $0.speechLocales = ["en-US"] }
        await store.send(.binding(.set(\.speaksReplies, true))) { $0.speaksReplies = true }
        await store.send(.binding(.set(\.allowsSwitchControl, false))) { $0.allowsSwitchControl = false }
        await store.send(.binding(.set(\.allowsAppControl, false))) { $0.allowsAppControl = false }
        await store.send(.binding(.set(\.speechLocale, "en-US"))) { $0.speechLocale = "en-US" }
        #expect(saved.value == ["speak true", "switch false", "apps false", "locale en-US"])
        await store.send(.resetConsentTapped) { $0.hasConsent = false }
    }

    @Test func actIsExplainedBeforeItIsTurnedOn() async {
        let isOn = LockIsolated(false), prompts = LockIsolated(0)
        let isUnattended = LockIsolated(true)
        #expect(isUnattended.value)
        let store = TestStore(initialState: ScreenGuideSettingsFeature.State()) { ScreenGuideSettingsFeature() } withDependencies: {
            $0.screenGuidePreferences.setAllowsAct = { isOn.setValue($0) }
            $0.screenGuidePreferences.actsWithoutConfirming = { isUnattended.value }
            $0.screenGuidePreferences.setActsWithoutConfirming = { isUnattended.setValue($0) }
            $0.screenGuideScreen.hasAccessibility = { prompts.value > 0 }
            $0.screenGuideScreen.requestAccessibility = { prompts.withValue { $0 += 1 } }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { isOn.value }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuidePreferences.allowsOpenListening = { false }
            $0.screenGuideModel.destination = { nil }
            $0.screenGuideModel.selected = { nil }
            $0.screenGuideScreen.hasScreenRecording = { false }
            $0.screenGuideVoice.microphone = { .denied }
            $0.screenGuideVoice.supportedLocales = { [] }
        }
        await store.send(.actToggled(true)) { $0.isExplainingAct = true }
        await store.send(.binding(.set(\.isExplainingAct, false))) { $0.isExplainingAct = false }
        #expect(!isOn.value)
        await store.send(.actToggled(true)) { $0.isExplainingAct = true }
        await store.send(.actConfirmed) { $0.isExplainingAct = false; $0.allowsAct = true }
        await store.receive(\.refresh) { $0.hasAccessibility = true; $0.microphone = .denied }
        await store.receive(\.speechLocalesLoaded)
        // Also not when something else had left it on.
        #expect(isOn.value && !isUnattended.value && prompts.value == 1)
        await store.send(.actToggled(false)) { $0.allowsAct = false }
        #expect(!isOn.value)
    }

    @Test func runningWithoutConfirmingIsExplainedAndEndsWithAct() async {
        let isOn = LockIsolated(true)
        let isUnattended = LockIsolated(false)
        var state = ScreenGuideSettingsFeature.State()
        state.allowsAct = true
        let store = TestStore(initialState: state) { ScreenGuideSettingsFeature() } withDependencies: {
            $0.screenGuidePreferences.allowsAct = { isOn.value }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.setAllowsAct = { isOn.setValue($0) }
            $0.screenGuidePreferences.setActsWithoutConfirming = { isUnattended.setValue($0) }
            $0.screenGuideScreen.hasAccessibility = { true }
        }
        await store.send(.unattendedToggled(true)) { $0.isExplainingUnattended = true }
        await store.send(.binding(.set(\.isExplainingUnattended, false))) { $0.isExplainingUnattended = false }
        #expect(!isUnattended.value)
        await store.send(.unattendedToggled(true)) { $0.isExplainingUnattended = true }
        await store.send(.unattendedConfirmed) { $0.isExplainingUnattended = false; $0.actsWithoutConfirming = true }
        #expect(isUnattended.value)
        await store.send(.unattendedToggled(false)) { $0.actsWithoutConfirming = false }
        #expect(!isUnattended.value)

        await store.send(.unattendedToggled(true)) { $0.isExplainingUnattended = true }
        await store.send(.unattendedConfirmed) { $0.isExplainingUnattended = false; $0.actsWithoutConfirming = true }
        await store.send(.actToggled(false)) { $0.allowsAct = false; $0.actsWithoutConfirming = false }
        #expect(!isOn.value && !isUnattended.value)
        // It cannot be turned on alone, not even by an explanation that was still open.
        await store.send(.unattendedToggled(true))
        await store.send(.unattendedConfirmed)
        #expect(!isUnattended.value)
        await store.send(.actToggled(true)) { $0.isExplainingAct = true }
        await store.send(.actConfirmed) { $0.isExplainingAct = false; $0.allowsAct = true }
        #expect(isOn.value && !isUnattended.value)
    }

    @Test func openListeningIsExplainedBeforeItIsTurnedOn() async {
        let isOn = LockIsolated(false)
        let store = TestStore(initialState: ScreenGuideSettingsFeature.State()) { ScreenGuideSettingsFeature() } withDependencies: {
            $0.screenGuidePreferences.setAllowsOpenListening = { isOn.setValue($0) }
        }
        await store.send(.openListeningToggled(true)) { $0.isExplainingOpenListening = true }
        await store.send(.binding(.set(\.isExplainingOpenListening, false))) { $0.isExplainingOpenListening = false }
        #expect(!isOn.value)
        await store.send(.openListeningToggled(true)) { $0.isExplainingOpenListening = true }
        #expect(!isOn.value)
        await store.send(.openListeningConfirmed) {
            $0.isExplainingOpenListening = false
            $0.allowsOpenListening = true
        }
        #expect(isOn.value)
        await store.send(.openListeningToggled(false)) { $0.allowsOpenListening = false }
        #expect(!isOn.value)
    }

    @Test func choosingAModelSavesItAndShowsWhereItSends() async {
        let ollama = ScreenGuideModelChoice(provider: "ollama", model: "llava")
        let claude = ScreenGuideModelChoice(provider: "claude", model: "claude-opus")
        let groups = [ScreenGuideModelGroup(id: "claude", title: "Claude", models: ["claude-opus"])]
        let selected = LockIsolated(ollama)
        var state = ScreenGuideSettingsFeature.State()
        state.model = ollama
        state.hasConsent = true
        let store = TestStore(initialState: state) { ScreenGuideSettingsFeature() } withDependencies: {
            $0.screenGuideModel.available = { groups }
            $0.screenGuideModel.selected = { selected.value }
            $0.screenGuideModel.select = { selected.setValue($0) }
            $0.screenGuideModel.destination = { .init(id: selected.value.provider, displayName: selected.value.provider) }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.hasConsent = { $0 == "ollama" }
        }
        await store.send(.loadModels)
        // A model that is not in the list stays selected.
        await store.receive(\.modelsLoaded) { $0.modelGroups = groups }
        await store.send(.modelSelected(claude)) {
            $0.model = claude
            $0.destination = .init(id: "claude", displayName: "claude")
            $0.hasConsent = false
        }
        #expect(selected.value == claude)
    }

    @Test func theModelForOperatingAppsIsSetAndClearedOnItsOwn() async {
        let stored = LockIsolated<ScreenGuideModelChoice?>(nil), agreed = LockIsolated<Set<String>>(["openai"])
        let claude = ScreenGuideModelChoice(provider: "claude", model: "claude-opus")
        var state = ScreenGuideSettingsFeature.State()
        state.model = claude
        state.destination = Self.destination
        // Selecting the model for questions would report being called.
        let store = TestStore(initialState: state) { ScreenGuideSettingsFeature() } withDependencies: {
            $0.screenGuideModel.selected = { claude }
            $0.screenGuideModel.destination = { Self.destination }
            $0.screenGuideModel.destinationOf = ModelFixture.destination
            $0.screenGuidePreferences.actModel = { stored.value }
            $0.screenGuidePreferences.setActModel = { stored.setValue($0) }
            $0.screenGuidePreferences.hasConsent = { agreed.value.contains($0) }
            $0.screenGuidePreferences.resetConsent = { agreed.setValue([]) }
        }
        // Agreed to for this model only, which can still be taken back.
        await store.send(.actModelSelected(ModelFixture.luna)) {
            $0.actModel = ModelFixture.luna
            $0.actDestination = ModelFixture.destination(ModelFixture.luna)
            $0.hasConsent = true
        }
        await store.send(.actModelSelected(nil)) { $0.actModel = nil; $0.actDestination = nil; $0.hasConsent = false }
        #expect(stored.value == nil)
        await store.send(.actModelSelected(ModelFixture.luna)) {
            $0.actModel = ModelFixture.luna
            $0.actDestination = ModelFixture.destination(ModelFixture.luna)
            $0.hasConsent = true
        }
        await store.send(.resetConsentTapped) { $0.hasConsent = false }
        #expect(agreed.value.isEmpty)
    }

    @Test func aStoredLanguageThisMacLacksStaysInThePicker() {
        var state = ScreenGuideSettingsFeature.State()
        state.speechLocales = ["de-DE", "en-US"]
        #expect(state.speechLocaleChoices == ["de-DE", "en-US"])
        state.speechLocale = "en-US"
        #expect(state.speechLocaleChoices == ["de-DE", "en-US"])
        state.speechLocale = "eo"
        #expect(state.speechLocaleChoices == ["de-DE", "en-US", "eo"])
    }

    @Test(arguments: [ScreenGuideMicrophoneAccess.undetermined, .denied])
    func theMicrophoneButtonAsksOnceThenOpensSettings(access: ScreenGuideMicrophoneAccess) async {
        let calls = LockIsolated<[String]>([])
        var state = ScreenGuideSettingsFeature.State()
        state.microphone = access
        let store = TestStore(initialState: state) { ScreenGuideSettingsFeature() } withDependencies: {
            $0.screenGuideVoice.requestMicrophone = { calls.withValue { $0.append("ask") } }
            $0.screenGuideVoice.openMicrophoneSettings = { calls.withValue { $0.append("open") } }
            $0.screenGuideVoice.microphone = { access }
            $0.screenGuideVoice.supportedLocales = { [] }
            $0.screenGuideModel.destination = { nil }
            $0.screenGuideModel.selected = { nil }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { false }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuidePreferences.allowsOpenListening = { false }
            $0.screenGuideScreen.hasScreenRecording = { false }
            $0.screenGuideScreen.hasAccessibility = { false }
        }
        await store.send(.microphoneTapped)
        await store.receive(\.refresh)
        await store.receive(\.speechLocalesLoaded)
        #expect(calls.value == [access == .undetermined ? "ask" : "open"])
    }
}
