#if DEBUG
import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

/// The DEBUG "bypass Plus paywall" toggle must re-run the root's entitlement fan-out immediately,
/// so Customize sliders and the Plus tabs never keep operating the Mac on a stale unlock.
@MainActor
struct RemoteAppFeatureDebugBypassTests {
    private let studio = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000E01")!, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)

    private let mixerSnapshot = RemoteSoundMixerSnapshot(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: [
        .init(id: "com.apple.Music", name: "Music", volume: 50, isMuted: false),
    ])
    private let brightnessSnapshot = RemoteBrightnessSnapshot(revision: 1, displays: [
        .init(id: 1, name: "Built-in Retina Display", control: .native, level: 0.7, hasError: false),
    ])
    private let menuBarSpacingSnapshot = RemoteMenuBarSpacingSnapshot.fixture()

    /// Customize is shown with live volume, brightness and spacing sliders; membership is inactive and every
    /// Plus child mirrors `bypassed` exactly as the last entitlement fan-out left it.
    private func sliderState(bypassed: Bool, defaults: UserDefaults) -> RemoteAppFeature.State {
        withDependencies {
            $0.defaultAppStorage = defaults
        } operation: {
            var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
            state.pairedMacs = [studio]
            state.selectedMacID = studio.id
            state.connectedMacIDs = [studio.id]
            state.selectedPage = .customize
            state.customize.isActive = true
            state.customize.macID = studio.id
            state.customize.loadGeneration = 1
            state.customize.layout = MacCustomizeLayout(macID: studio.id, entries: [
                .init(id: "mixer.system", size: .wide),
                .init(id: "brightness.1", size: .wide),
                .init(id: "menuBarSpacing", size: .wide),
            ])
            state.customize.storage = .loaded
            state.plusAccess.hasResolvedEntitlement = true
            state.plusAccess.entitlement = .inactive
            state.plusAccess.$bypassPlusPaywall.withLock { $0 = bypassed }
            state.customize.isEntitled = bypassed
            state.trackpad.isEntitled = bypassed
            state.aphrodite.isEntitled = bypassed
            state.screenshots.isEntitled = bypassed
            state.soundMixer.isEntitled = bypassed
            state.soundMixer.selectedMacID = studio.id
            state.soundMixer.connectionState = .authenticated
            state.soundMixer.isVisible = true
            state.soundMixer.isStreamRequested = true
            state.soundMixer.isStreaming = true
            state.soundMixer.snapshot = mixerSnapshot
            state.brightness.isEntitled = bypassed
            state.brightness.selectedMacID = studio.id
            state.brightness.connectionState = .authenticated
            state.brightness.isVisible = true
            state.brightness.isStreamRequested = true
            state.brightness.isStreaming = true
            state.brightness.snapshot = brightnessSnapshot
            state.menuBarSpacing.isEntitled = bypassed
            state.menuBarSpacing.selectedMacID = studio.id
            state.menuBarSpacing.connectionState = .authenticated
            state.menuBarSpacing.isVisible = true
            state.menuBarSpacing.isStreamRequested = true
            state.menuBarSpacing.isStreaming = true
            state.menuBarSpacing.snapshot = menuBarSpacingSnapshot
            return state
        }
    }

    private func isolatedDefaults() -> UserDefaults {
        UserDefaults(suiteName: "debug-bypass-\(UUID().uuidString)")!
    }

    @Test func turningTheBypassOffLocksEveryPlusFeatureAndCustomizeSlidersStopReachingTheMac() async {
        let defaults = isolatedDefaults()
        let mixerCommands = LockIsolated<[RemoteSoundMixerCommand]>([])
        let brightnessCommands = LockIsolated<[RemoteBrightnessCommand]>([])
        let spacingCommands = LockIsolated<[RemoteMenuBarSpacingCommand]>([])
        let store = TestStore(initialState: sliderState(bypassed: true, defaults: defaults)) { RemoteAppFeature() } withDependencies: {
            $0.defaultAppStorage = defaults
            $0.continuousClock = TestClock()
            $0.remoteConnection.sendSoundMixer = { command in mixerCommands.withValue { $0.append(command) } }
            $0.remoteConnection.sendBrightness = { command in brightnessCommands.withValue { $0.append(command) } }
            $0.remoteConnection.sendMenuBarSpacing = { command in spacingCommands.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off
        #expect(store.state.plusAccess.canAccess)

        // What the debug menu does: flip the shared flag, then the access feature reports the change.
        store.state.plusAccess.$bypassPlusPaywall.withLock { $0 = false }
        await store.send(.plusAccess(.debugBypassChanged(false)))
        await store.settleBypass()

        #expect(store.state.plusAccess.canAccess == false)
        #expect(store.state.soundMixer.isEntitled == false)
        #expect(store.state.brightness.isEntitled == false)
        #expect(store.state.menuBarSpacing.isEntitled == false)
        #expect(store.state.screenshots.isEntitled == false)
        #expect(store.state.trackpad.isEntitled == false)
        #expect(store.state.aphrodite.isEntitled == false)
        #expect(store.state.customize.isEntitled == false)

        await store.send(.customize(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40))))
        await store.settleBypass()
        #expect(store.state.paywall != nil)
        #expect(store.state.paywallFeature == .soundMixer)
        #expect(store.state.soundMixer.draftVolumes.isEmpty)
        #expect(mixerCommands.value.isEmpty)
        #expect(brightnessCommands.value.isEmpty)

        await store.send(.customize(.moduleOperated(.menuBarSpacingChanged(6))))
        await store.settleBypass()
        #expect(store.state.menuBarSpacing.draftSpacing == nil)
        #expect(spacingCommands.value.isEmpty)
    }

    @Test func turningTheBypassOnUnlocksEveryPlusFeatureImmediately() async {
        let defaults = isolatedDefaults()
        let store = TestStore(initialState: sliderState(bypassed: false, defaults: defaults)) { RemoteAppFeature() } withDependencies: {
            $0.defaultAppStorage = defaults
            $0.continuousClock = TestClock()
            $0.remoteConnection.sendSoundMixer = { _ in }
            $0.remoteConnection.sendBrightness = { _ in }
            $0.remoteConnection.sendMenuBarSpacing = { _ in }
        }
        store.exhaustivity = .off
        #expect(store.state.plusAccess.canAccess == false)

        store.state.plusAccess.$bypassPlusPaywall.withLock { $0 = true }
        await store.send(.plusAccess(.debugBypassChanged(true)))
        await store.settleBypass()

        #expect(store.state.soundMixer.isEntitled)
        #expect(store.state.brightness.isEntitled)
        #expect(store.state.menuBarSpacing.isEntitled)
        #expect(store.state.screenshots.isEntitled)
        #expect(store.state.trackpad.isEntitled)
        #expect(store.state.aphrodite.isEntitled)
        #expect(store.state.customize.isEntitled)

        // The debounced send waits on the test clock, so only the forwarded slider change is awaited.
        await store.send(.customize(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40))))
        await store.receive(\.soundMixer.volumeChanged)
        #expect(store.state.paywall == nil)
        #expect(store.state.soundMixer.draftVolumes[RemoteSoundMixerFeature.systemKey] == 40)
    }

    @Test(arguments: [false, true])
    func debugMenuToggleReachesTheRootThroughThePlusAccessTask(turnOn: Bool) async {
        let defaults = isolatedDefaults()
        let (updates, continuation) = AsyncStream<RemoteSubscriptionEntitlement>.makeStream()
        let store = TestStore(initialState: sliderState(bypassed: turnOn == false, defaults: defaults)) { RemoteAppFeature() } withDependencies: {
            $0.defaultAppStorage = defaults
            $0.continuousClock = TestClock()
            $0.remoteSubscription.currentEntitlement = { .inactive }
            $0.remoteSubscription.entitlementUpdates = { updates }
            $0.remoteConnection.sendSoundMixer = { _ in }
            $0.remoteConnection.sendBrightness = { _ in }
            $0.remoteConnection.sendMenuBarSpacing = { _ in }
        }
        store.exhaustivity = .off
        let debug = withDependencies {
            $0.defaultAppStorage = defaults
        } operation: {
            TestStore(initialState: RemoteDebugMenuFeature.State()) { RemoteDebugMenuFeature() } withDependencies: {
                $0.defaultAppStorage = defaults
            }
        }

        // The task's observation stays alive, so drain received actions without waiting for effects to finish.
        let task = await store.send(.plusAccess(.task))
        await store.receive(.plusAccess(.entitlementResponse(1, .inactive)))
        await store.skipReceivedActions(strict: false)
        await debug.send(.bypassPaywallChanged(turnOn)) { $0.$bypassPlusPaywall.withLock { $0 = turnOn } }
        await store.receive(.plusAccess(.debugBypassChanged(turnOn)))
        await store.skipReceivedActions(strict: false)

        #expect(store.state.plusAccess.canAccess == turnOn)
        #expect(store.state.soundMixer.isEntitled == turnOn)
        #expect(store.state.brightness.isEntitled == turnOn)
        #expect(store.state.menuBarSpacing.isEntitled == turnOn)
        #expect(store.state.homeAssistant.isEntitled == turnOn)
        #expect(store.state.screenshots.isEntitled == turnOn)
        #expect(store.state.trackpad.isEntitled == turnOn)
        #expect(store.state.aphrodite.isEntitled == turnOn)
        #expect(store.state.customize.isEntitled == turnOn)

        continuation.finish()
        await task.cancel()
        await store.settleBypass()
    }
}

private extension TestStore {
    /// Lets effect-delivered actions (and the effects they start) apply to `store.state`.
    func settleBypass() async {
        for _ in 0..<5 {
            await skipReceivedActions(strict: false)
            await finish()
        }
        await skipReceivedActions(strict: false)
    }
}
#endif
