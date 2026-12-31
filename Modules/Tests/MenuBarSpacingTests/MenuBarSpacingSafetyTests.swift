import ComposableArchitecture
import Foundation
import Testing
@testable import MenuBarSpacing

@MainActor
struct MenuBarSpacingApplyGuardTests {
    private let clock = TestClock()

    private func loaded(_ client: MenuBarSpacingClient) async -> StoreOf<MenuBarSpacingFeature> {
        let store = Store(initialState: MenuBarSpacingFeature.State()) { MenuBarSpacingFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.menuBarSpacingClient = client
        }
        store.send(.appeared(hostID: UUID()))
        await waitUntil { store.isLoaded && store.isScanning == false }
        return store
    }

    @Test func appsThatNeedCareAreNeverPreselected() async {
        let careful = MenuBarSpacingApp(
            id: "vpn", bundleID: "com.wireguard.macos", name: "vpn", hasDockIcon: false, isPending: true, needsCare: true
        )
        let fake = FakeSpacingClient(owners: .init(status: .complete, apps: [.sample("a"), careful], manualNames: []))
        let store = await loaded(fake.client)
        store.send(.applyTapped)
        #expect(store.selection == ["a"])
        store.send(.selectionToggled(id: "vpn"))
        #expect(store.selection == ["a", "vpn"])
    }

    @Test func nothingCanBeConfirmedWithADraftOrDuringAScan() async {
        let fake = FakeSpacingClient()
        let store = await loaded(fake.client)
        store.send(.spacingChanged(4))
        #expect(store.canApply == false)
        store.send(.spacingCommitted)
        await waitUntil { store.savedSpacing == 4 && store.isScanning == false }
        #expect(store.canApply)
        await fake.scanGate.close()
        store.send(.refresh)
        #expect(store.canApply == false)
        store.send(.applyTapped)
        #expect(store.isConfirming == false)
        await fake.scanGate.open()
    }

    @Test func onlyOneScanRunsAndOneMoreIsQueued() async {
        let fake = FakeSpacingClient()
        let store = await loaded(fake.client)
        await fake.scanGate.close()
        for _ in 0..<5 { store.send(.refresh) }
        await waitUntil { fake.scanCount.value == 2 }
        await settle(clock)
        #expect(fake.scanCount.value == 2)
        await fake.scanGate.open()
        await waitUntil { store.isScanning == false }
        #expect(fake.scanCount.value == 3)
    }

    @Test func resetRemovesAStoredValueEvenWhenItLooksLikeTheDefault() async {
        let fake = FakeSpacingClient(stored: 16)
        var client = fake.client
        client.hasStoredOverride = { true }
        let store = await loaded(client)
        await waitUntil { store.canReset }
        store.send(.resetTapped)
        await settle(clock)
        await clock.advance(by: .milliseconds(300))
        await waitUntil { fake.startedSaves == [16] }
    }

    @Test func resetIsDisabledWithNothingToRemove() async {
        let store = await loaded(FakeSpacingClient(stored: 16).client)
        #expect(store.canReset == false)
    }

    @Test(arguments: [true, false])
    func anAppThatCouldNotBeReopenedCanBeOpened(succeeds: Bool) async {
        let fake = FakeSpacingClient()
        let opened = LockIsolated<[String]>([])
        var client = fake.client
        client.reopen = { id in
            opened.withValue { $0.append(id) }
            return succeeds
        }
        let store = await loaded(client)
        store.send(.applyRequested(ids: ["a", "b"]))
        await waitUntil { fake.applied.count == 1 }
        fake.finishRun(["a": .couldNotReopen, "b": .stillRunning])
        await waitUntil { store.isApplying == false }
        store.send(.openTapped(id: "b"))
        store.send(.openTapped(id: "a"))
        await waitUntil { opened.value == ["a"] }
        await settle(clock)
        #expect(store.report?.results["a"] == (succeeds ? .reopened : .couldNotReopen))
    }
}

@MainActor
struct MenuBarAppRestarterSafetyTests {
    private let clock = TestClock()

    private func drive(until condition: () -> Bool, step: Duration = .milliseconds(200), limit: Int = 4_000) async {
        await settle(clock)
        for _ in 0..<limit where condition() == false { await clock.advance(by: step) }
        #expect(condition())
    }

    private func run(_ restarter: MenuBarAppRestarter, _ ids: [String]) -> (LockIsolated<MenuBarSpacingReport?>, LockIsolated<Bool>) {
        let last = LockIsolated<MenuBarSpacingReport?>(nil)
        let done = LockIsolated(false)
        Task {
            for await report in await restarter.run(ids) { last.setValue(report) }
            done.setValue(true)
        }
        return (last, done)
    }

    @Test func reopenIsRetriedAfterAboutOneThreeAndTenSeconds() async {
        let apps = FakeMenuBarApps(["a": .init(reopenResults: [false, false, false, true])])
        let (last, done) = run(MenuBarAppRestarter(control: apps.control, clock: clock), ["a"])
        await drive { apps.opens(of: "a") == 1 }
        await clock.advance(by: .seconds(2))
        #expect(apps.opens(of: "a") == 2)
        await clock.advance(by: .seconds(4))
        #expect(apps.opens(of: "a") == 3)
        await clock.advance(by: .seconds(7))
        #expect(apps.opens(of: "a") == 3)
        await drive { done.value }
        #expect(last.value?.results == ["a": .reopened])
    }

    @Test func aReopenThatNeverAnswersDoesNotHangTheRun() async {
        let apps = FakeMenuBarApps(["a": .init(), "b": .init()])
        var control = apps.control
        let reopen = control.reopen
        let never = Gate()
        await never.close()
        control.reopen = { id in
            if id == "a" { await never.pass() }
            return await reopen(id)
        }
        let (last, done) = run(MenuBarAppRestarter(control: control, clock: clock), ["a", "b"])
        await drive { done.value }
        #expect(last.value?.results == ["a": .couldNotReopen, "b": .reopened])
        await never.open()
    }

    @Test func anExitAfterTheRunIsStillReopenedForTenMinutes() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false)])
        let (last, done) = run(MenuBarAppRestarter(control: apps.control, clock: clock), ["a"])
        await drive { done.value }
        #expect(last.value?.results == ["a": .stillRunning])
        await clock.advance(by: .seconds(300))
        apps.exit("a")
        await drive { apps.opens(of: "a") == 1 }
    }

    @Test func theQuietWatchEnds() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false)])
        let restarter = MenuBarAppRestarter(control: apps.control, clock: clock)
        let (_, done) = run(restarter, ["a"])
        await drive { done.value }
        for _ in 0..<700 { await clock.advance(by: .seconds(1)) }
        apps.exit("a")
        for _ in 0..<5 { await clock.advance(by: .seconds(1)) }
        #expect(apps.opens(of: "a") == 0)
        #expect(await restarter.prepareForTermination() == [])
    }

    @Test func terminationAsksNoFurtherAppAndHandsOverTheOneStillRunning() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false), "b": .init()])
        let restarter = MenuBarAppRestarter(control: apps.control, clock: clock)
        let (last, done) = run(restarter, ["a", "b"])
        await drive { apps.quits(of: "a") == 1 }
        let handover = LockIsolated<[String]?>(nil)
        Task { let owed = await restarter.prepareForTermination(); handover.setValue(owed) }
        await drive { handover.value != nil && done.value }
        #expect(handover.value == ["a"])
        #expect(apps.quits(of: "b") == 0)
        #expect(last.value?.results == ["b": .skipped])
        // Nothing new starts while the app is quitting.
        let (_, ignored) = run(restarter, ["b"])
        await drive { ignored.value }
        #expect(apps.quits(of: "b") == 0)
    }

    @Test func terminationFinishesTheReopenInProgress() async {
        let apps = FakeMenuBarApps(["a": .init(), "b": .init()])
        var control = apps.control
        let reopen = control.reopen
        let gate = Gate()
        await gate.close()
        let started = LockIsolated(false)
        control.reopen = { id in
            started.setValue(true)
            await gate.pass()
            return await reopen(id)
        }
        let restarter = MenuBarAppRestarter(control: control, clock: clock)
        let (_, done) = run(restarter, ["a", "b"])
        await drive { started.value }
        let handover = LockIsolated<[String]?>(nil)
        Task { let owed = await restarter.prepareForTermination(); handover.setValue(owed) }
        await settle(clock)
        #expect(handover.value == nil)
        await gate.open()
        await drive { handover.value != nil && done.value }
        #expect(handover.value == [])
        #expect(apps.quits(of: "b") == 0)
    }

    @Test func terminationDoesNotWaitForeverAndHandsOverAClosedApp() async {
        let apps = FakeMenuBarApps(["a": .init()])
        var control = apps.control
        let never = Gate()
        await never.close()
        let started = LockIsolated(false)
        control.reopen = { _ in
            started.setValue(true)
            await never.pass()
            return false
        }
        let restarter = MenuBarAppRestarter(control: control, clock: clock)
        _ = run(restarter, ["a"])
        await drive { started.value }
        let handover = LockIsolated<[String]?>(nil)
        Task { let owed = await restarter.prepareForTermination(); handover.setValue(owed) }
        await drive { handover.value != nil }
        #expect(handover.value == ["a"])
        await never.open()
    }
}
