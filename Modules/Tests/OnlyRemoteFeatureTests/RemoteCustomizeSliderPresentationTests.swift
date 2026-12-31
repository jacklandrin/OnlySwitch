import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeSliderPresentationTests {
    private let system = RemoteSoundMixerFeature.systemKey

    private func mixerState(_ snapshot: RemoteSoundMixerSnapshot?, streaming: Bool = true) -> RemoteSoundMixerFeature.State {
        var state = RemoteSoundMixerFeature.State()
        state.connectionState = .authenticated
        state.snapshot = snapshot
        state.isStreaming = streaming
        return state
    }

    private func brightnessState(_ snapshot: RemoteBrightnessSnapshot?, streaming: Bool = true) -> RemoteBrightnessFeature.State {
        var state = RemoteBrightnessFeature.State()
        state.connectionState = .authenticated
        state.isStreaming = streaming
        state.snapshot = snapshot
        return state
    }

    private let displays = RemoteBrightnessSnapshot(revision: 1, displays: [
        .init(id: 1, name: "Built-in Retina Display", control: .native, level: 0.7, hasError: false),
        .init(id: 2, name: "TV", control: .unavailable, level: 1, hasError: false),
        .init(id: 4, name: "Studio Display", control: .ddc, level: 0.25, hasError: false),
    ])

    @Test func volumeIsLoadingUntilTheFirstSnapshotAndUnavailableOffline() {
        let loading = RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: mixerState(nil))
        #expect(loading.status == .loading)
        #expect(loading.isEnabled == false)
        for connection in [DashboardFeature.ConnectionState.offline(nil), .idle, .connecting, .revoked] {
            var offline = mixerState(nil)
            offline.connectionState = connection
            #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: offline).status == .unavailable)
        }
    }

    @Test func aSnapshotWithoutAStreamIsStillLoading() {
        let state = mixerState(.init(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: []), streaming: false)
        let presentation = RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: state)
        #expect(presentation.status == .loading)
        #expect(presentation.value == 30)
        #expect(presentation.isEnabled == false)
    }

    @Test func systemVolumeIsReadyWhileStreamingAndPrefersTheDraft() {
        var state = mixerState(.init(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: []))
        let ready = RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: state)
        #expect(ready == .init(title: "System Volume", symbol: "speaker.wave.2.fill", value: 30, isMuted: nil, status: .ready))
        #expect(ready.isEnabled)
        state.draftVolumes[system] = 55
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: state).value == 55)
        let unsupported = mixerState(.init(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: [], isSystemVolumeAvailable: false))
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: unsupported).status == .unavailable)
        let mixerOff = mixerState(.init(revision: 1, isEnabled: false, systemVolume: 30, output: nil, apps: []))
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: mixerOff).status == .unavailable)
    }

    @Test func appVolumeShowsTheAppOrNotRunningWithTheSavedTitle() {
        var state = mixerState(.init(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: [
            .init(id: "com.apple.Music", name: "Music", volume: 70, isMuted: true),
        ]))
        let music = RemoteCustomizeSliderPresentation.volume(target: "com.apple.Music", fallbackTitle: "Old Name", state: state)
        #expect(music == .init(title: "Music", symbol: "app.badge", value: 70, isMuted: true, status: .ready))
        state.draftVolumes["com.apple.Music"] = 12
        #expect(RemoteCustomizeSliderPresentation.volume(target: "com.apple.Music", fallbackTitle: nil, state: state).value == 12)

        let gone = RemoteCustomizeSliderPresentation.volume(target: "com.spotify.client", fallbackTitle: "Spotify", state: state)
        #expect(gone.title == "Spotify")
        #expect(gone.status == .notRunning)
        #expect(gone.isEnabled == false)
        // Without a saved title the bundle id is the last resort.
        #expect(RemoteCustomizeSliderPresentation.volume(target: "com.spotify.client", fallbackTitle: nil, state: state).title == "com.spotify.client")
    }

    @Test func brightnessUsesPercentAndReportsDisconnectedOrUncontrollableDisplays() {
        let state = brightnessState(displays)
        let builtIn = RemoteCustomizeSliderPresentation.brightness(displayID: 1, fallbackTitle: nil, state: state)
        #expect(builtIn.title == "Built-in Retina Display")
        #expect(builtIn.symbol == "laptopcomputer")
        #expect(abs(builtIn.value - 70) < 0.0001)
        #expect(builtIn.status == .ready)
        #expect(builtIn.isMuted == nil)
        let external = RemoteCustomizeSliderPresentation.brightness(displayID: 4, fallbackTitle: "Old Name", state: state)
        #expect(external.title == "Studio Display")
        #expect(external.symbol == "display")
        #expect(abs(external.value - 25) < 0.0001)
        #expect(RemoteCustomizeSliderPresentation.brightness(displayID: 2, fallbackTitle: nil, state: state).status == .unavailable)
        let missing = RemoteCustomizeSliderPresentation.brightness(displayID: 3, fallbackTitle: "Studio Display", state: state)
        #expect(missing.title == "Studio Display")
        #expect(missing.status == .disconnected)
        #expect(missing.isEnabled == false)
    }

    @Test func brightnessPrefersTheDraftLevel() {
        var state = brightnessState(displays)
        state.draftLevels[1] = 0.4
        #expect(abs(RemoteCustomizeSliderPresentation.brightness(displayID: 1, fallbackTitle: nil, state: state).value - 40) < 0.0001)
    }

    @Test func brightnessIsLoadingUntilStreamingAndUnavailableOffline() {
        #expect(RemoteCustomizeSliderPresentation.brightness(displayID: 1, fallbackTitle: nil, state: brightnessState(nil)).status == .loading)
        #expect(RemoteCustomizeSliderPresentation.brightness(displayID: 1, fallbackTitle: nil, state: brightnessState(displays, streaming: false)).status == .loading)
        var offline = brightnessState(nil)
        offline.connectionState = .offline("Lost")
        #expect(RemoteCustomizeSliderPresentation.brightness(displayID: 1, fallbackTitle: "Studio", state: offline).status == .unavailable)
    }

    private func spacingState(_ snapshot: RemoteMenuBarSpacingSnapshot?, streaming: Bool = true) -> RemoteMenuBarSpacingFeature.State {
        var state = RemoteMenuBarSpacingFeature.State()
        state.connectionState = .authenticated
        state.isStreaming = streaming
        state.snapshot = snapshot
        return state
    }

    @Test(arguments: [(0, 0.0), (6, 25), (12, 50), (24, 100)])
    func menuBarSpacingFillsTheSliderButShowsPoints(spacing: Int, value: Double) {
        let presentation = RemoteCustomizeSliderPresentation.menuBarSpacing(state: spacingState(.fixture(spacing: spacing)))
        #expect(presentation.title == "Menu Bar Spacing")
        #expect(presentation.symbol == "arrow.left.and.right.square")
        #expect(abs(presentation.value - value) < 0.0001)
        #expect(presentation.valueText == "\(spacing) points")
        #expect(presentation.isMuted == nil)
        #expect(presentation.status == .ready)
    }

    @Test func menuBarSpacingPrefersTheDraft() {
        var state = spacingState(.fixture(spacing: 12))
        state.draftSpacing = 18
        let presentation = RemoteCustomizeSliderPresentation.menuBarSpacing(state: state)
        #expect(abs(presentation.value - 75) < 0.0001)
        #expect(presentation.valueText == "18 points")
    }

    @Test func menuBarSpacingIsDisabledWithoutLiveDataAndWhileAppsReopen() {
        #expect(RemoteCustomizeSliderPresentation.menuBarSpacing(state: spacingState(nil)).status == .loading)
        #expect(RemoteCustomizeSliderPresentation.menuBarSpacing(state: spacingState(.fixture(), streaming: false)).status == .loading)
        #expect(RemoteCustomizeSliderPresentation.menuBarSpacing(state: spacingState(.fixture(isApplying: true))).isEnabled == false)
        #expect(RemoteCustomizeSliderPresentation.menuBarSpacing(state: spacingState(nil)).valueText == "—")
        var oldMac = spacingState(nil, streaming: false)
        oldMac.availabilityMessage = "This Mac needs a newer OnlySwitch version to use Menu Bar Spacing."
        #expect(RemoteCustomizeSliderPresentation.menuBarSpacing(state: oldMac).status == .unavailable)
        var offline = spacingState(nil)
        offline.connectionState = .offline("Lost")
        #expect(RemoteCustomizeSliderPresentation.menuBarSpacing(state: offline).status == .unavailable)
    }

    @Test func otherSlidersKeepTheirPercentText() {
        let state = brightnessState(displays)
        #expect(RemoteCustomizeSliderPresentation.brightness(displayID: 1, fallbackTitle: nil, state: state).valueText == nil)
    }

    @MainActor
    @Test func theSharedSliderKeepsItsDefaultTextAndStep() {
        let slider = RemoteMixerSlider(label: "Volume", value: 30, onChange: { _ in }, onEditingChanged: { _ in })
        #expect(slider.valueText == nil)
        #expect(slider.accessibilityStep == 5)
    }

    @Test func readySlidersIgnoreEntitlementSoATouchReachesThePaywallGate() {
        var mixer = mixerState(.init(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: []))
        mixer.isEntitled = false
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: mixer).isEnabled)
        var brightness = brightnessState(displays)
        brightness.isEntitled = false
        #expect(RemoteCustomizeSliderPresentation.brightness(displayID: 1, fallbackTitle: nil, state: brightness).isEnabled)
        var spacing = spacingState(.fixture())
        spacing.isEntitled = false
        #expect(RemoteCustomizeSliderPresentation.menuBarSpacing(state: spacing).isEnabled)
    }
}
