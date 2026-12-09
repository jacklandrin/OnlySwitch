import ComposableArchitecture
import Foundation
import Testing
@testable import OnlyControl

@MainActor
struct NowPlayingFeatureTests {
    private static func snapshot(_ source: OnlyControlMediaSource, playing: Bool = true, title: String = "Song",
                                 access: NowPlayingAccess = .granted) -> NowPlayingSnapshot {
        .init(source: source, title: title, subtitle: "Artist", artwork: nil, isPlaying: playing,
              progress: nil, commands: [.playPause, .next], access: access)
    }

    // MARK: Polling

    @Test func activatingSourcesFetchesImmediatelyThenPolls() async {
        let clock = TestClock()
        let calls = LockIsolated(0)
        let store = TestStore(initialState: NowPlayingFeature.State()) { NowPlayingFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.nowPlaying = .init(snapshot: { source in calls.withValue { $0 += 1 }; return Self.snapshot(source) })
        }
        await store.send(.setActiveSources([.spotify])) { $0.activeSources = [.spotify] }
        await store.receive(\.snapshotsLoaded) { $0.snapshots = [.spotify: Self.snapshot(.spotify)] }
        await clock.advance(by: NowPlayingFeature.pollInterval)
        await store.receive(\.snapshotsLoaded)
        #expect(calls.value == 2)
        await store.send(.setActiveSources([])) { $0.activeSources = [] }
        await clock.advance(by: .seconds(10))
        #expect(calls.value == 2)
    }

    @Test func pollIntervalIsTwoSeconds() {
        #expect(NowPlayingFeature.pollInterval == .seconds(2))
    }

    @Test func multipleSourcesLoadInCanonicalOrder() async {
        let clock = TestClock()
        let order = LockIsolated<[OnlyControlMediaSource]>([])
        let store = TestStore(initialState: NowPlayingFeature.State()) { NowPlayingFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.nowPlaying = .init(snapshot: { source in order.withValue { $0.append(source) }; return Self.snapshot(source) })
        }
        await store.send(.setActiveSources([.backgroundNoise, .radio, .spotify])) { $0.activeSources = [.backgroundNoise, .radio, .spotify] }
        await store.receive(.snapshotsLoaded([Self.snapshot(.radio), Self.snapshot(.spotify), Self.snapshot(.backgroundNoise)])) {
            $0.snapshots = [.radio: Self.snapshot(.radio), .spotify: Self.snapshot(.spotify), .backgroundNoise: Self.snapshot(.backgroundNoise)]
        }
        #expect(order.value == [.radio, .spotify, .backgroundNoise])
        await store.send(.setActiveSources([])) { $0.activeSources = [] }
    }

    @Test func settingTheSameSourcesDoesNotRestartPolling() async {
        let clock = TestClock()
        let calls = LockIsolated(0)
        let store = TestStore(initialState: NowPlayingFeature.State()) { NowPlayingFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.nowPlaying = .init(snapshot: { source in calls.withValue { $0 += 1 }; return Self.snapshot(source) })
        }
        await store.send(.setActiveSources([.radio])) { $0.activeSources = [.radio] }
        await store.receive(\.snapshotsLoaded) { $0.snapshots = [.radio: Self.snapshot(.radio)] }
        await store.send(.setActiveSources([.radio]))
        #expect(calls.value == 1)
        await store.send(.setActiveSources([])) { $0.activeSources = [] }
    }

    @Test func changingSourcesRestartsPollingForTheNewSet() async {
        let clock = TestClock()
        let polled = LockIsolated<[OnlyControlMediaSource]>([])
        let store = TestStore(initialState: NowPlayingFeature.State()) { NowPlayingFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.nowPlaying = .init(snapshot: { source in polled.withValue { $0.append(source) }; return Self.snapshot(source) })
        }
        await store.send(.setActiveSources([.radio])) { $0.activeSources = [.radio] }
        await store.receive(\.snapshotsLoaded) { $0.snapshots = [.radio: Self.snapshot(.radio)] }
        await store.send(.setActiveSources([.spotify])) { $0.activeSources = [.spotify] }
        await store.receive(\.snapshotsLoaded) { $0.snapshots[.spotify] = Self.snapshot(.spotify) }
        await clock.advance(by: NowPlayingFeature.pollInterval)
        await store.receive(\.snapshotsLoaded)
        #expect(polled.value == [.radio, .spotify, .spotify])
        await store.send(.setActiveSources([])) { $0.activeSources = [] }
    }

    @Test func pollingNeverRequestsAccess() async {
        let clock = TestClock()
        let store = TestStore(initialState: NowPlayingFeature.State()) { NowPlayingFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.nowPlaying = .init(snapshot: { Self.snapshot($0, access: .notDetermined) },
                                  requestAccess: { _ in Issue.record("polling must not request access"); return .denied })
        }
        await store.send(.setActiveSources([.appleMusic])) { $0.activeSources = [.appleMusic] }
        await store.receive(\.snapshotsLoaded) { $0.snapshots = [.appleMusic: Self.snapshot(.appleMusic, access: .notDetermined)] }
        await clock.advance(by: NowPlayingFeature.pollInterval)
        await store.receive(\.snapshotsLoaded)
        await store.send(.setActiveSources([])) { $0.activeSources = [] }
    }

    @Test func refreshWithoutActiveSourcesDoesNothing() async {
        let store = TestStore(initialState: NowPlayingFeature.State()) { NowPlayingFeature() } withDependencies: {
            $0.nowPlaying = .init(snapshot: { source in Issue.record("must not load"); return Self.snapshot(source) })
        }
        await store.send(.refresh)
    }

    @Test func loadedSnapshotsReplaceOnlyTheirOwnSource() async {
        let store = TestStore(initialState: NowPlayingFeature.State(snapshots: [.radio: Self.snapshot(.radio), .spotify: Self.snapshot(.spotify)])) {
            NowPlayingFeature()
        }
        await store.send(.snapshotsLoaded([Self.snapshot(.spotify, playing: false, title: "Other")])) {
            $0.snapshots[.spotify] = Self.snapshot(.spotify, playing: false, title: "Other")
        }
    }

    // MARK: Commands

    @Test func playPauseIsOptimisticThenRefreshes() async {
        let performed = LockIsolated<[NowPlayingCommand]>([])
        let store = TestStore(initialState: NowPlayingFeature.State(activeSources: [.radio], snapshots: [.radio: Self.snapshot(.radio, playing: false)])) {
            NowPlayingFeature()
        } withDependencies: {
            $0.nowPlaying = .init(snapshot: { Self.snapshot($0) }, perform: { command, _ in performed.withValue { $0.append(command) } })
        }
        await store.send(.commandTapped(.playPause, .radio)) { $0.snapshots[.radio]?.isPlaying = true }
        await store.receive(\.refresh)
        await store.receive(\.snapshotsLoaded) // fresh snapshot equals the optimistic state
        #expect(performed.value == [.playPause])
    }

    @Test func nextDoesNotToggleIsPlaying() async {
        let performed = LockIsolated<[NowPlayingCommand]>([])
        let store = TestStore(initialState: NowPlayingFeature.State(activeSources: [.spotify], snapshots: [.spotify: Self.snapshot(.spotify)])) {
            NowPlayingFeature()
        } withDependencies: {
            $0.nowPlaying = .init(snapshot: { Self.snapshot($0, title: "Next Song") },
                                  perform: { command, source in performed.withValue { $0.append(command) }; #expect(source == .spotify) })
        }
        await store.send(.commandTapped(.next, .spotify))
        await store.receive(\.refresh)
        await store.receive(\.snapshotsLoaded) { $0.snapshots[.spotify] = Self.snapshot(.spotify, title: "Next Song") }
        #expect(performed.value == [.next])
    }

    @Test func unsupportedCommandIsIgnored() async {
        let store = TestStore(initialState: NowPlayingFeature.State(snapshots: [.spotify: Self.snapshot(.spotify)])) { NowPlayingFeature() } withDependencies: {
            $0.nowPlaying = .init(perform: { _, _ in Issue.record("unsupported command must not be performed") })
        }
        await store.send(.commandTapped(.previous, .spotify))
    }

    @Test func commandWithoutSnapshotIsIgnored() async {
        let store = TestStore(initialState: NowPlayingFeature.State()) { NowPlayingFeature() } withDependencies: {
            $0.nowPlaying = .init(perform: { _, _ in Issue.record("must not perform without a snapshot") })
        }
        await store.send(.commandTapped(.playPause, .radio))
    }

    // MARK: Access

    @Test func grantAccessRequestsOnceAndRefreshes() async {
        let requests = LockIsolated(0)
        let (gate, release) = AsyncStream<Void>.makeStream()
        let store = TestStore(initialState: NowPlayingFeature.State(activeSources: [.appleMusic],
                                                                    snapshots: [.appleMusic: Self.snapshot(.appleMusic, access: .notDetermined)])) {
            NowPlayingFeature()
        } withDependencies: {
            $0.nowPlaying = .init(snapshot: { Self.snapshot($0) }, requestAccess: { _ in
                requests.withValue { $0 += 1 }
                for await _ in gate { break }
                return .granted
            })
        }
        await store.send(.grantAccessTapped(.appleMusic)) { $0.requestingAccess = [.appleMusic] }
        await store.send(.grantAccessTapped(.appleMusic)) // ignored while in flight
        release.yield()
        release.finish()
        await store.receive(\.accessResolved) {
            $0.requestingAccess = []
            $0.snapshots[.appleMusic]?.access = .granted
        }
        await store.receive(\.refresh)
        await store.receive(\.snapshotsLoaded) // equals the state already updated above
        #expect(requests.value == 1)
    }

    @Test func deniedAccessIsRecorded() async {
        let store = TestStore(initialState: NowPlayingFeature.State(snapshots: [.spotify: Self.snapshot(.spotify, access: .notDetermined)])) {
            NowPlayingFeature()
        } withDependencies: {
            $0.nowPlaying = .init(requestAccess: { _ in .denied })
        }
        await store.send(.grantAccessTapped(.spotify)) { $0.requestingAccess = [.spotify] }
        await store.receive(.accessResolved(.spotify, .denied)) {
            $0.requestingAccess = []
            $0.snapshots[.spotify]?.access = .denied
        }
        await store.receive(\.refresh) // no active sources: nothing is loaded
    }

    @Test(arguments: [OnlyControlMediaSource.radio, .backgroundNoise])
    func grantAccessIsIgnoredForSourcesThatDoNotNeedIt(source: OnlyControlMediaSource) async {
        let store = TestStore(initialState: NowPlayingFeature.State()) { NowPlayingFeature() } withDependencies: {
            $0.nowPlaying = .init(requestAccess: { _ in Issue.record("must not request access"); return .denied })
        }
        await store.send(.grantAccessTapped(source))
    }

    // MARK: App and settings

    @Test func openAppAndSettingsCallTheClient() async {
        let opened = LockIsolated<[OnlyControlMediaSource]>([])
        let settings = LockIsolated(0)
        let store = TestStore(initialState: NowPlayingFeature.State()) { NowPlayingFeature() } withDependencies: {
            $0.nowPlaying = .init(openApp: { source in opened.withValue { $0.append(source) } },
                                  openAutomationSettings: { settings.withValue { $0 += 1 } })
        }
        await store.send(.openAppTapped(.spotify))
        await store.send(.openAutomationSettingsTapped)
        await store.finish()
        #expect(opened.value == [.spotify])
        #expect(settings.value == 1)
    }

    // MARK: Models

    @Test func progressInterpolatesOnlyWhilePlayingAndClamps() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let progress = NowPlayingProgress(elapsed: 10, duration: 30, capturedAt: t0)
        #expect(progress.elapsed(at: t0.addingTimeInterval(5), isPlaying: true) == 15)
        #expect(progress.elapsed(at: t0.addingTimeInterval(100), isPlaying: true) == 30)
        #expect(progress.elapsed(at: t0.addingTimeInterval(5), isPlaying: false) == 10)
        #expect(progress.elapsed(at: t0.addingTimeInterval(-50), isPlaying: true) == 0)
    }

    @Test func progressWithoutDurationIsZero() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        #expect(NowPlayingProgress(elapsed: 10, duration: 0, capturedAt: t0).elapsed(at: t0.addingTimeInterval(5), isPlaying: true) == 0)
    }

    @Test func idleSnapshotHasNoContentOrCommands() {
        let idle = NowPlayingSnapshot.idle(.appleMusic, access: .appNotRunning)
        #expect(idle.title == nil)
        #expect(idle.subtitle == nil)
        #expect(idle.artwork == nil)
        #expect(idle.progress == nil)
        #expect(!idle.isPlaying)
        #expect(idle.commands.isEmpty)
        #expect(idle.access == .appNotRunning)
    }

    @Test func defaultClientIsInert() async {
        let client = NowPlayingClient()
        #expect(await client.snapshot(.radio) == .idle(.radio, access: .unavailable))
        #expect(await client.requestAccess(.spotify) == .unavailable)
    }
}
