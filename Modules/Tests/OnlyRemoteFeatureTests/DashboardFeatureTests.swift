import ComposableArchitecture
import Foundation
import RemoteCore
import SwiftUI
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct DashboardFeatureTests {
    private let mac = PairedMac(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000201")!,
        displayName: "Studio",
        lastEndpointDescription: nil,
        lastConnectedAt: nil,
        requiresPairing: false
    )

    @Test func tileIconsUseFixedVisualSize() {
        #expect(ControlTileView.iconSize == 28)
    }

    @Test func accessibilityDynamicTypeUsesOneColumnForReadableControls() {
        #expect(DashboardView.gridStrategy(
            horizontal: .compact,
            vertical: .regular,
            dynamicTypeSize: .accessibility3
        ) == .fixed(count: 1))
    }

    @Test func compactPortraitKeepsTwoReachableColumnsAtStandardType() {
        #expect(DashboardView.gridStrategy(
            horizontal: .compact,
            vertical: .regular,
            dynamicTypeSize: .large
        ) == .fixed(count: 2))
    }

    @Test func iPadAndLandscapeUseSpaciousPointerSafeTiles() {
        #expect(DashboardView.gridStrategy(
            horizontal: .regular,
            vertical: .regular,
            dynamicTypeSize: .large
        ) == .adaptive(minimum: 240))
        #expect(DashboardView.gridStrategy(
            horizontal: .compact,
            vertical: .compact,
            dynamicTypeSize: .large
        ) == .adaptive(minimum: 220))
    }

    @Test func macPickerPreservesFullSelectedNameForAccessibility() {
        let longName = "p200300fe5700cdb61cf16e5542f6a6bc.dip0.t-ipconnect.de"
        let selected = PairedMac(
            id: UUID(),
            displayName: longName,
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )
        let picker = MacPickerView(
            macs: [selected],
            selectedMacID: selected.id,
            select: { _ in }
        )

        #expect(picker.selectedName == longName)
    }

    @Test func serverProcessingStatusDisablesNewActionUntilAuthoritativeUpdateArrives() async {
        let state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: .init(
                id: .darkMode,
                isAvailable: true,
                unavailableReason: nil,
                isOn: false,
                secondaryInformation: nil,
                isProcessing: true,
                revision: 1,
                updatedAt: .now
            )
        )
        let store = TestStore(initialState: state) { DashboardFeature() }

        #expect(store.state.canTrigger(.darkMode) == false)
        await store.send(.tileTapped(.darkMode))
        #expect(store.state.requestsInFlight.isEmpty)
    }

    @Test func tilePresentationMakesFreshOnAndOffUnambiguous() {
        let on = ControlTilePresentation(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: .init(value: status(id: .darkMode, isOn: true, revision: 1), isStale: false),
            connectionState: .authenticated,
            isRequestInFlight: false,
            actionFailure: nil
        )
        let off = ControlTilePresentation(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: .init(value: status(id: .darkMode, isOn: false, revision: 2), isStale: false),
            connectionState: .authenticated,
            isRequestInFlight: false,
            actionFailure: nil
        )

        #expect(on.visualState == .on)
        #expect(on.lastKnownIsOn == true)
        #expect(on.accessibilityValue == "On")
        #expect(off.visualState == .off)
        #expect(off.lastKnownIsOn == false)
        #expect(off.accessibilityValue == "Off")
    }

    @Test func tilePresentationPrioritizesPendingThenConnectionSafetyOverLastKnownState() {
        let staleStatus = DashboardFeature.TileStatus(
            value: status(id: .darkMode, isOn: false, revision: 3),
            isStale: true
        )
        let pending = ControlTilePresentation(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: staleStatus,
            connectionState: .authenticated,
            isRequestInFlight: true,
            actionFailure: nil
        )
        let stale = ControlTilePresentation(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: staleStatus,
            connectionState: .connecting,
            isRequestInFlight: false,
            actionFailure: nil
        )
        let offline = ControlTilePresentation(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: staleStatus,
            connectionState: .offline(nil),
            isRequestInFlight: false,
            actionFailure: nil
        )

        #expect(pending.visualState == .pending)
        #expect(pending.lastKnownIsOn == false)
        #expect(stale.visualState == .stale)
        #expect(stale.accessibilityValue == "Offline, showing last known status")
        #expect(offline.visualState == .offline)
        #expect(offline.lastKnownIsOn == false)
    }

    @Test func tilePresentationRetainsLastKnownValueForFailureAndUnavailableStates() {
        let current = DashboardFeature.TileStatus(
            value: status(id: .darkMode, isOn: true, revision: 4),
            isStale: false
        )
        let failed = ControlTilePresentation(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: current,
            connectionState: .authenticated,
            isRequestInFlight: false,
            actionFailure: "The Mac could not complete this action."
        )
        let unavailable = ControlTilePresentation(
            descriptor: .init(
                id: .darkMode,
                title: "Dark Mode",
                behavior: .switch,
                icon: .systemSymbol("moon"),
                isAvailable: false,
                unavailableReason: "This Mac does not support Dark Mode",
                isDestructive: false,
                supportsStatus: true,
                supportsSecondaryInformation: false
            ),
            status: current,
            connectionState: .authenticated,
            isRequestInFlight: false,
            actionFailure: nil
        )

        #expect(failed.visualState == .failed)
        #expect(failed.lastKnownIsOn == true)
        #expect(failed.accessibilityValue == "Action Failed")
        #expect(unavailable.visualState == .unavailable)
        #expect(unavailable.unavailableReason == "This Mac does not support Dark Mode")
    }

    @Test func taskSubscribesOnlyToSelectedTiles() async {
        let subscriptions = DashboardSubscriptionRecorder()
        var state = DashboardFeature.State(
            pairedMacs: [],
            selectedMacID: nil,
            descriptors: [
                descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
                descriptor(id: .mute, title: "Mute", behavior: .switch),
            ],
            statuses: [:],
            orderedSelectedIDs: [.darkMode, .mute],
            requestsInFlight: [],
            connectionState: .authenticated
        )
        state.hasAcceptedLiveCatalog = true
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { await subscriptions.record($0) }
        }

        await store.send(.task) { $0.isActive = true }
        await store.receive(.subscriptionStarted([.darkMode, .mute]))
        await store.finish()
        #expect(await subscriptions.values == [[.darkMode, .mute]])
    }

    @Test func customizeControlsAreSubscribedAlongsideDashboardTiles() async {
        let subscriptions = DashboardSubscriptionRecorder()
        var state = DashboardFeature.State(
            pairedMacs: [mac],
            selectedMacID: mac.id,
            descriptors: [
                descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
                descriptor(id: .mute, title: "Mute", behavior: .switch),
            ],
            orderedSelectedIDs: [.darkMode],
            connectionState: .authenticated
        )
        state.hasAcceptedLiveCatalog = true
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { await subscriptions.record($0) }
        }

        // `.emptyTrash` is not in this Mac's catalog, so it is never sent to the Mac.
        await store.send(.extraSubscriptionsChanged([.mute, .emptyTrash])) {
            $0.extraSubscriptionControlIDs = [.mute, .emptyTrash]
        }
        await store.receive(.subscriptionStarted([.darkMode, .mute]))
        #expect(store.state.subscriptionControlIDs == [.darkMode, .mute])
        await store.send(.extraSubscriptionsChanged([.mute, .emptyTrash]))   // unchanged: no resubscribe

        // Removing the last Customize control falls back to the Controls tiles only.
        await store.send(.extraSubscriptionsChanged([])) {
            $0.extraSubscriptionControlIDs = []
        }
        await store.receive(.subscriptionStarted([.darkMode]))
        await store.finish()
        #expect(await subscriptions.values == [[.darkMode, .mute], [.darkMode]])
    }

    @Test func customizeControlsAlreadyShownAsTilesAreSubscribedOnce() async {
        let subscriptions = DashboardSubscriptionRecorder()
        var state = DashboardFeature.State(
            pairedMacs: [mac],
            selectedMacID: mac.id,
            descriptors: [descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch)],
            orderedSelectedIDs: [.darkMode],
            connectionState: .authenticated
        )
        state.hasAcceptedLiveCatalog = true
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { await subscriptions.record($0) }
        }

        await store.send(.extraSubscriptionsChanged([.darkMode])) {
            $0.extraSubscriptionControlIDs = [.darkMode]
        }
        await store.receive(.subscriptionStarted([.darkMode]))
        await store.finish()
        #expect(await subscriptions.values == [[.darkMode]])
    }

    @Test func customizeControlsWaitForTheLiveCatalogBeforeSubscribing() async {
        let subscriptions = DashboardSubscriptionRecorder()
        let state = DashboardFeature.State(
            pairedMacs: [mac],
            selectedMacID: mac.id,
            descriptors: [
                descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
                descriptor(id: .mute, title: "Mute", behavior: .switch),
            ],
            orderedSelectedIDs: [.darkMode],
            connectionState: .connecting
        )
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { await subscriptions.record($0) }
        }

        await store.send(.extraSubscriptionsChanged([.mute])) {
            $0.extraSubscriptionControlIDs = [.mute]
        }
        await store.finish()
        #expect(await subscriptions.values.isEmpty)
        #expect(store.state.subscriptionControlIDs == [.darkMode, .mute])
    }

    @Test func initialLiveCatalogFiltersStaleSelectedControlsBeforeSubscription() async {
        let subscriptions = DashboardSubscriptionRecorder()
        let desktopPet = RemoteControlID(kind: .builtIn, value: "549755813888")
        let state = DashboardFeature.State(
            pairedMacs: [mac],
            selectedMacID: mac.id,
            descriptors: [
                descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
                descriptor(id: desktopPet, title: "Desktop Pet", behavior: .switch),
            ],
            statuses: [:],
            orderedSelectedIDs: [.darkMode, desktopPet],
            requestsInFlight: [],
            connectionState: .connecting
        )
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { await subscriptions.record($0) }
        }

        let sessionID = UUID()
        await store.send(.connectionEvent(.sessionStarted(mac.id, sessionID))) {
            $0.activeSessionID = sessionID
            $0.awaitingInitialCatalog = true
        }
        await store.send(.connectionEvent(.authenticated(mac.id))) {
            $0.connectionState = .authenticated
        }
        await store.send(.connectionEvent(.catalog(
            mac.id,
            1,
            [self.descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch)]
        ))) {
            $0.descriptors = [self.descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch)]
            $0.catalogRevision = 1
            $0.awaitingInitialCatalog = false
            $0.hasAcceptedLiveCatalog = true
        }
        await store.receive(.subscriptionStarted([.darkMode]))
        await store.finish()
        #expect(await subscriptions.values == [[.darkMode]])
    }

    @Test func disconnectMarksStatusStaleAndDisablesActions() async {
        let status = status(id: .darkMode, isOn: true, revision: 1)
        let state = DashboardFeature.State(
            pairedMacs: [mac],
            selectedMacID: mac.id,
            descriptors: [descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch)],
            statuses: [.darkMode: .init(value: status, isStale: false)],
            orderedSelectedIDs: [.darkMode],
            requestsInFlight: [],
            connectionState: .authenticated
        )
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { _ in }
        }

        await store.send(.connectionEvent(.offline(mac.id, "Mac went to sleep"))) {
            $0.connectionState = .offline("Mac went to sleep")
            $0.activeSessionID = nil
            $0.statuses[.darkMode]?.isStale = true
        }
        #expect(!store.state.canSendActions)
    }

    @Test func destructiveControlRequiresConfirmationBeforeSending() async {
        let sent = DashboardActionRecorder()
        let state = makeState(
            descriptor: descriptor(id: .emptyTrash, title: "Empty Trash", behavior: .button, destructive: true),
            status: status(id: .emptyTrash, isOn: nil, revision: 1)
        )
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.send = { try await sent.send($0) }
        }

        await store.send(.tileTapped(.emptyTrash)) {
            $0.alert = .confirmDestructive(controlID: .emptyTrash, controlTitle: "Empty Trash", macName: "Studio")
        }
        #expect(await sent.requests.isEmpty)
    }

    @Test func nonDestructiveSwitchWaitsForAuthoritativeStatus() async {
        let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000301")!
        let oldStatus = status(id: .darkMode, isOn: false, revision: 4)
        let result = RemoteActionResult(
            requestID: requestID,
            result: .success(status(id: .darkMode, isOn: true, revision: 5))
        )
        let state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: oldStatus
        )
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.uuid = UUIDGenerator { requestID }
            $0.remoteConnection.send = { _ in result }
        }

        await store.send(.tileTapped(.darkMode)) {
            $0.requestsInFlight = [.darkMode]
            $0.requestIDs[.darkMode] = requestID
        }
        #expect(store.state.statuses[.darkMode]?.value == oldStatus)
        await store.receive(.actionResponse(.darkMode, requestID, .success(result))) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
            $0.statuses[.darkMode] = .init(value: self.status(id: .darkMode, isOn: true, revision: 5), isStale: false)
        }
    }

    @Test func duplicateAndOlderStatusRevisionsAreIgnored() async {
        let current = status(id: .darkMode, isOn: true, revision: 7)
        let state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: current
        )
        let store = TestStore(initialState: state) { DashboardFeature() }

        await store.send(.connectionEvent(.status(mac.id, status(id: .darkMode, isOn: false, revision: 7))))
        await store.send(.connectionEvent(.status(mac.id, status(id: .darkMode, isOn: false, revision: 6))))
        #expect(store.state.statuses[.darkMode]?.value == current)
    }

    @Test func firstLiveSnapshotsOverrideHigherRevisionCacheForNewSession() async {
        let sessionID = UUID(uuidString: "00000000-0000-0000-0000-000000000401")!
        let cachedDescriptor = descriptor(id: .darkMode, title: "Cached Dark Mode", behavior: .switch)
        let liveDescriptor = descriptor(id: .darkMode, title: "Live Dark Mode", behavior: .switch)
        var state = makeState(
            descriptor: cachedDescriptor,
            status: status(id: .darkMode, isOn: false, revision: 99)
        )
        state.catalogRevision = 99
        let liveStatus = status(id: .darkMode, isOn: true, revision: 1)
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { _ in }
        }

        await store.send(.connectionEvent(.sessionStarted(mac.id, sessionID))) {
            $0.activeSessionID = sessionID
            $0.awaitingInitialCatalog = true
            $0.liveStatusControlIDs = []
            $0.statuses[.darkMode]?.isStale = true
        }
        await store.send(.connectionEvent(.catalog(mac.id, 1, [liveDescriptor]))) {
            $0.catalogRevision = 1
            $0.descriptors = [liveDescriptor]
            $0.awaitingInitialCatalog = false
            $0.hasAcceptedLiveCatalog = true
        }
        // Accepting the live catalog while authenticated (re)subscribes to the visible controls.
        await store.receive(.subscriptionStarted([.darkMode]))
        await store.send(.connectionEvent(.statusSnapshot(mac.id, [liveStatus]))) {
            $0.statuses[.darkMode] = .init(value: liveStatus, isStale: false)
            $0.liveStatusControlIDs = [.darkMode]
        }

        await store.send(.connectionEvent(.catalog(mac.id, 1, [cachedDescriptor])))
        await store.send(.connectionEvent(.status(mac.id, status(id: .darkMode, isOn: false, revision: 1))))
        #expect(store.state.descriptors[id: .darkMode] == liveDescriptor)
        #expect(store.state.statuses[.darkMode]?.value == liveStatus)
    }

    @Test func catalogInvalidationPreservesTilesUntilSameRevisionSnapshotArrives() async {
        let current = descriptor(id: .darkMode, title: "Current", behavior: .switch)
        let refreshed = descriptor(id: .darkMode, title: "Refreshed", behavior: .switch)
        var state = makeState(descriptor: current, status: status(id: .darkMode, isOn: true, revision: 3))
        state.catalogRevision = 3
        state.awaitingInitialCatalog = false
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { _ in }
        }

        await store.send(.connectionEvent(.catalogInvalidated(mac.id, 4))) {
            $0.pendingCatalogRevision = 4
        }
        #expect(store.state.descriptors[id: .darkMode] == current)
        await store.send(.connectionEvent(.catalog(mac.id, 4, [refreshed]))) {
            $0.catalogRevision = 4
            $0.descriptors = [refreshed]
            $0.pendingCatalogRevision = nil
            $0.hasAcceptedLiveCatalog = true
        }
        await store.receive(.subscriptionStarted([.darkMode]))
    }

    @Test func offlineRecoveryClearsPendingCatalogRefresh() async {
        var state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: true, revision: 3)
        )
        state.catalogRevision = 3
        state.pendingCatalogRevision = 4
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { _ in }
        }

        await store.send(.connectionEvent(.offline(mac.id, "Catalog refresh failed"))) {
            $0.connectionState = .offline("Catalog refresh failed")
            $0.activeSessionID = nil
            $0.pendingCatalogRevision = nil
            $0.statuses[.darkMode]?.isStale = true
        }

        #expect(store.state.canSendActions == false)
        let newSessionID = UUID()
        await store.send(.connectionEvent(.sessionStarted(mac.id, newSessionID))) {
            $0.activeSessionID = newSessionID
            $0.awaitingInitialCatalog = true
            $0.hasAcceptedLiveCatalog = false
            $0.liveStatusControlIDs = []
        }
        // The new session has no live catalog yet, so authentication alone does not subscribe.
        await store.send(.connectionEvent(.authenticated(mac.id))) {
            $0.connectionState = .authenticated
        }
        await store.send(.connectionEvent(.catalog(mac.id, 4, Array(store.state.descriptors)))) {
            $0.catalogRevision = 4
            $0.awaitingInitialCatalog = false
            $0.hasAcceptedLiveCatalog = true
        }
        await store.receive(.subscriptionStarted([.darkMode]))
        await store.send(.connectionEvent(.statusSnapshot(mac.id, [
            status(id: .darkMode, isOn: true, revision: 4),
        ]))) {
            $0.statuses[.darkMode] = .init(
                value: status(id: .darkMode, isOn: true, revision: 4),
                isStale: false
            )
            $0.liveStatusControlIDs = [.darkMode]
        }
        #expect(store.state.pendingCatalogRevision == nil)
        #expect(store.state.canSendActions)
    }

    @Test func newerPushedStatusIsAuthoritative() async {
        let state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 7)
        )
        let newer = status(id: .darkMode, isOn: true, revision: 8)
        let store = TestStore(initialState: state) { DashboardFeature() }

        await store.send(.connectionEvent(.status(mac.id, newer))) {
            $0.statuses[.darkMode] = .init(value: newer, isStale: false)
        }
    }

    @Test func actionFailureRestoresIdleStateAndShowsSafeError() async {
        let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000302")!
        let failure = RemoteProtocolError(code: .executionFailed, message: "The Mac could not complete this action.")
        let state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 2)
        )
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.uuid = UUIDGenerator { requestID }
            $0.remoteConnection.send = { _ in throw failure }
        }

        await store.send(.tileTapped(.darkMode)) {
            $0.requestsInFlight = [.darkMode]
            $0.requestIDs[.darkMode] = requestID
        }
        await store.receive(.actionResponse(.darkMode, requestID, .failure(failure))) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
            $0.actionFailures[.darkMode] = failure.message
            $0.alert = .actionFailed(message: failure.message)
        }
        #expect(store.state.statuses[.darkMode]?.value.isOn == false)
    }

    @Test func retryingAControlClearsItsPreviousFailureBeforeSending() async {
        let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000306")!
        let sent = DashboardActionRecorder()
        var state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 2)
        )
        state.actionFailures = [.darkMode: "The Mac could not complete this action."]
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.uuid = UUIDGenerator { requestID }
            $0.remoteConnection.send = { try await sent.send($0) }
        }

        await store.send(.tileTapped(.darkMode)) {
            $0.requestsInFlight = [.darkMode]
            $0.requestIDs = [.darkMode: requestID]
            $0.actionFailures = [:]
        }
        await store.receive(.actionResponse(
            .darkMode,
            requestID,
            .success(.init(requestID: requestID, result: .success(nil)))
        )) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
        }
        #expect(await sent.requests == [.init(
            requestID: requestID,
            controlID: .darkMode,
            action: .setState(true)
        )])
    }

    @Test func authoritativePushedStatusClearsOnlyThatTilesActionFailure() async {
        var state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 2)
        )
        state.actionFailures = [.darkMode: "The Mac could not complete this action."]
        let updated = status(id: .darkMode, isOn: true, revision: 3)
        let store = TestStore(initialState: state) { DashboardFeature() }

        await store.send(.connectionEvent(.status(mac.id, updated))) {
            $0.statuses[.darkMode] = .init(value: updated, isStale: false)
            $0.actionFailures = [:]
        }
    }

    @Test func timedOutActionRetriesOnlyAfterConfirmationWithSameRequestIdentity() async {
        let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000402")!
        let sent = DashboardActionRecorder()
        let timeout = RemoteProtocolError(code: .requestTimedOut, message: "The Mac did not respond in time")
        let state = makeState(
            descriptor: descriptor(id: .emptyTrash, title: "Empty Trash", behavior: .button, destructive: true),
            status: status(id: .emptyTrash, isOn: nil, revision: 1)
        )
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.uuid = UUIDGenerator { requestID }
            $0.remoteConnection.send = {
                _ = try await sent.send($0)
                throw timeout
            }
        }

        await store.send(.tileTapped(.emptyTrash)) {
            $0.alert = .confirmDestructive(controlID: .emptyTrash, controlTitle: "Empty Trash", macName: "Studio")
        }
        await store.send(.alert(.presented(.confirmDestructive(.emptyTrash)))) {
            $0.alert = nil
            $0.requestsInFlight = [.emptyTrash]
            $0.requestIDs[.emptyTrash] = requestID
        }
        let invocation = RemoteActionInvocation(
            macID: mac.id,
            sessionID: store.state.activeSessionID!,
            request: .init(requestID: requestID, controlID: .emptyTrash, action: .trigger)
        )
        await store.receive(.actionCompleted(.emptyTrash, invocation, .failure(timeout))) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
            $0.retryInvocations[.emptyTrash] = invocation
            $0.alert = .actionTimedOut(controlID: .emptyTrash, destructive: true)
        }
        #expect(await sent.invocations == [invocation])

        await store.send(.alert(.presented(.retryTimedOut(.emptyTrash)))) {
            $0.alert = nil
            $0.retryInvocations[.emptyTrash] = nil
            $0.requestsInFlight = [.emptyTrash]
            $0.requestIDs[.emptyTrash] = requestID
        }
        await store.receive(.actionCompleted(.emptyTrash, invocation, .failure(timeout))) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
            $0.retryInvocations[.emptyTrash] = invocation
            $0.alert = .actionTimedOut(controlID: .emptyTrash, destructive: true)
        }
        #expect(await sent.invocations == [invocation, invocation])
    }

    @Test func goingOfflineCancelsActiveActionAndIgnoresItsLateResponse() async {
        let probe = DashboardActionCancellationProbe()
        let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000403")!
        let state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 2)
        )
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.uuid = UUIDGenerator { requestID }
            $0.remoteConnection.send = { try await probe.send($0) }
        }

        await store.send(.tileTapped(.darkMode)) {
            $0.requestsInFlight = [.darkMode]
            $0.requestIDs[.darkMode] = requestID
        }
        await probe.waitUntilStarted()
        await store.send(.connectionEvent(.offline(mac.id, "Sleeping"))) {
            $0.connectionState = .offline("Sleeping")
            $0.activeSessionID = nil
            $0.statuses[.darkMode]?.isStale = true
            $0.requestsInFlight = []
            $0.requestIDs = [:]
        }
        await probe.waitUntilCancelled()
        #expect(await probe.wasCancelled)
    }

    @Test func switchingMacCancelsActiveAction() async {
        let probe = DashboardActionCancellationProbe()
        let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000405")!
        let other = PairedMac(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000202")!,
            displayName: "Laptop",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )
        let state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 2)
        )
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.uuid = UUIDGenerator { requestID }
            $0.remoteConnection.send = { try await probe.send($0) }
            $0.remoteConnection.subscribe = { _ in }
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.loadStatuses = { _ in nil }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.tileTapped(.darkMode))
        await probe.waitUntilStarted()
        await store.send(.synchronize([mac, other], other.id, .connecting))
        #expect(await probe.cancellationObserved())
    }

    @Test func anotherMacEventsCannotOverwriteSelectedMac() async {
        let otherID = UUID(uuidString: "00000000-0000-0000-0000-000000000202")!
        let current = status(id: .darkMode, isOn: false, revision: 2)
        let state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: current
        )
        let store = TestStore(initialState: state) { DashboardFeature() }

        await store.send(.connectionEvent(.status(otherID, status(id: .darkMode, isOn: true, revision: 99))))
        #expect(store.state.statuses[.darkMode]?.value == current)
    }

    @Test func delayedEqualRevisionCacheCannotOverwriteLiveStatus() async {
        let live = status(id: .darkMode, isOn: true, revision: 9)
        let cached = status(id: .darkMode, isOn: false, revision: 9)
        var state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: live
        )
        state.selectionGeneration = 2
        let layout = MacDashboardLayout(macID: mac.id, selectedControlIDs: [.darkMode], order: [.darkMode])
        let cache = RemoteCatalogCache(revision: 1, controls: Array(state.descriptors))
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { _ in Issue.record("Subscribing must wait for the live catalog") }
        }

        // The cached catalog is applied, but only an accepted live catalog starts the subscription.
        await store.send(.selectedDataLoaded(2, mac.id, .success(layout, cache, [cached]))) {
            $0.catalogRevision = 1
        }
        #expect(store.state.statuses[.darkMode] == .init(value: live, isStale: false))
    }

    @Test func delayedHigherRevisionCacheCannotOverwriteNewSessionSnapshot() async {
        let live = status(id: .darkMode, isOn: true, revision: 1)
        let cached = status(id: .darkMode, isOn: false, revision: 99)
        var state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 88)
        )
        state.selectionGeneration = 2
        state.activeSessionID = UUID(uuidString: "00000000-0000-0000-0000-000000000404")!
        state.liveStatusControlIDs = []
        let layout = MacDashboardLayout(macID: mac.id, selectedControlIDs: [.darkMode], order: [.darkMode])
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { _ in Issue.record("Subscribing must wait for the live catalog") }
        }

        await store.send(.connectionEvent(.statusSnapshot(mac.id, [live]))) {
            $0.statuses[.darkMode] = .init(value: live, isStale: false)
            $0.liveStatusControlIDs = [.darkMode]
        }
        // The new session has not delivered its catalog yet, so the cache load does not subscribe.
        await store.send(.selectedDataLoaded(2, mac.id, .success(layout, nil, [cached])))
        #expect(store.state.statuses[.darkMode]?.value == live)
    }

    @Test func delayedHigherRevisionCatalogCacheCannotOverwriteAcceptedSessionCatalog() async {
        let sessionID = UUID(uuidString: "00000000-0000-0000-0000-000000000405")!
        let liveDescriptor = descriptor(id: .darkMode, title: "Live Dark Mode", behavior: .switch)
        let cachedDescriptor = descriptor(id: .darkMode, title: "Cached Dark Mode", behavior: .switch)
        var state = makeState(
            descriptor: cachedDescriptor,
            status: status(id: .darkMode, isOn: true, revision: 1)
        )
        state.catalogRevision = 88
        state.selectionGeneration = 2
        state.hasAcceptedLiveCatalog = true
        let layout = MacDashboardLayout(macID: mac.id, selectedControlIDs: [.darkMode], order: [.darkMode])
        let cache = RemoteCatalogCache(revision: 99, controls: [cachedDescriptor])
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { _ in }
        }

        await store.send(.connectionEvent(.sessionStarted(mac.id, sessionID))) {
            $0.activeSessionID = sessionID
            $0.awaitingInitialCatalog = true
            $0.hasAcceptedLiveCatalog = false
            $0.liveStatusControlIDs = []
            $0.statuses[.darkMode]?.isStale = true
        }
        await store.send(.connectionEvent(.catalog(mac.id, 1, [liveDescriptor]))) {
            $0.catalogRevision = 1
            $0.descriptors = [liveDescriptor]
            $0.awaitingInitialCatalog = false
            $0.hasAcceptedLiveCatalog = true
        }
        await store.receive(.subscriptionStarted([.darkMode]))
        await store.send(.selectedDataLoaded(2, mac.id, .success(layout, cache, [])))

        #expect(store.state.catalogRevision == 1)
        #expect(store.state.descriptors[id: .darkMode] == liveDescriptor)
        await store.receive(.subscriptionStarted([.darkMode]))
    }

    @Test func catalogRefreshBoundariesDisableActions() async {
        let initialRecorder = DashboardActionRecorder()
        var awaitingState = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 1)
        )
        awaitingState.awaitingInitialCatalog = true
        let awaitingStore = TestStore(initialState: awaitingState) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.send = { try await initialRecorder.send($0) }
        }

        await awaitingStore.send(.tileTapped(.darkMode))
        #expect(await initialRecorder.requests.isEmpty)

        let invalidationRecorder = DashboardActionRecorder()
        var invalidatedState = makeState(
            descriptor: descriptor(id: .emptyTrash, title: "Empty Trash", behavior: .button, destructive: true),
            status: status(id: .emptyTrash, isOn: nil, revision: 1)
        )
        invalidatedState.pendingCatalogRevision = 2
        let invalidatedStore = TestStore(initialState: invalidatedState) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.send = { try await invalidationRecorder.send($0) }
        }

        await invalidatedStore.send(.tileTapped(.emptyTrash))
        #expect(invalidatedStore.state.alert == nil)
        #expect(await invalidationRecorder.requests.isEmpty)
    }

    @Test func delayedOlderCatalogCacheCannotOverwriteLiveCatalog() async {
        let liveDescriptor = descriptor(id: .darkMode, title: "Live Dark Mode", behavior: .switch)
        let cachedDescriptor = descriptor(id: .darkMode, title: "Cached Dark Mode", behavior: .switch)
        var state = makeState(
            descriptor: liveDescriptor,
            status: status(id: .darkMode, isOn: true, revision: 9)
        )
        state.catalogRevision = 10
        state.selectionGeneration = 2
        state.hasAcceptedLiveCatalog = true
        let layout = MacDashboardLayout(macID: mac.id, selectedControlIDs: [.darkMode], order: [.darkMode])
        let cache = RemoteCatalogCache(revision: 9, controls: [cachedDescriptor])
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { _ in }
        }

        await store.send(.selectedDataLoaded(2, mac.id, .success(layout, cache, [])))
        #expect(store.state.catalogRevision == 10)
        #expect(store.state.descriptors[id: .darkMode] == liveDescriptor)
        await store.receive(.subscriptionStarted([.darkMode]))
    }

    @Test func delayedCacheFailureCannotClearLiveData() async {
        let liveDescriptor = descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch)
        let liveStatus = status(id: .darkMode, isOn: true, revision: 9)
        var state = makeState(descriptor: liveDescriptor, status: liveStatus)
        state.catalogRevision = 10
        state.selectionGeneration = 2
        state.hasAcceptedLiveCatalog = true
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { _ in }
        }

        await store.send(.selectedDataLoaded(2, mac.id, .failure))
        #expect(store.state.catalogRevision == 10)
        #expect(store.state.descriptors[id: .darkMode] == liveDescriptor)
        #expect(store.state.statuses[.darkMode]?.value == liveStatus)
        await store.receive(.subscriptionStarted([.darkMode]))
    }

    @Test func lateFailureForOlderRequestCannotAffectNewerRequest() async {
        let oldRequestID = UUID(uuidString: "00000000-0000-0000-0000-000000000303")!
        let newRequestID = UUID(uuidString: "00000000-0000-0000-0000-000000000304")!
        let failure = RemoteProtocolError(code: .requestTimedOut, message: "Timed out")
        var state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 2)
        )
        state.requestsInFlight = [.darkMode]
        state.requestIDs[.darkMode] = newRequestID
        let store = TestStore(initialState: state) { DashboardFeature() }

        await store.send(.actionResponse(.darkMode, oldRequestID, .failure(failure)))
        #expect(store.state.requestsInFlight == [.darkMode])
        #expect(store.state.requestIDs[.darkMode] == newRequestID)
        #expect(store.state.alert == nil)
    }

    @Test func lateFailureAfterDisconnectDoesNotShowAlert() async {
        let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000305")!
        let failure = RemoteProtocolError(code: .requestTimedOut, message: "Timed out")
        var state = makeState(
            descriptor: descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
            status: status(id: .darkMode, isOn: false, revision: 2)
        )
        state.connectionState = .offline(nil)
        let store = TestStore(initialState: state) { DashboardFeature() }

        await store.send(.actionResponse(.darkMode, requestID, .failure(failure)))
        #expect(store.state.alert == nil)
    }

    @Test func reviewDemoDashboardDarkModeActionChangesOnlyTheDemoTileState() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let connection = RemoteConnectionClient.reviewDemo(runtime: runtime)
        let persistence = RemotePersistenceClient.reviewDemo(runtime: runtime)
        let macID = RemoteReviewDemoRuntime.studioMacID
        let snapshot = await connection.snapshot()
        let sessionID = try #require(snapshot.authenticatedSessionID)
        let layout = try #require(try await persistence.loadLayout(macID))
        let catalog = try #require(try await persistence.loadCatalog(macID))
        let savedStatuses = try #require(try await persistence.loadStatuses(macID))
        let initialDarkMode = try #require(savedStatuses.first(where: { $0.id == .darkMode }))
        let requestID = UUID(uuidString: "00000000-0000-0000-0000-00000000D102")!
        let studio = try #require((try await persistence.loadPairedMacs()).first(where: { $0.id == macID }))
        var state = DashboardFeature.State(
            pairedMacs: [studio],
            selectedMacID: macID,
            descriptors: .init(uniqueElements: catalog.controls),
            catalogRevision: catalog.revision,
            statuses: Dictionary(uniqueKeysWithValues: savedStatuses.map { ($0.id, .init(value: $0, isStale: false)) }),
            orderedSelectedIDs: layout.order,
            connectionState: .authenticated,
            isActive: true
        )
        state.activeSessionID = sessionID
        state.liveStatusControlIDs = Set(savedStatuses.map(\.id))
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection = connection
            $0.remotePersistence = persistence
            $0.uuid = UUIDGenerator { requestID }
        }

        await store.send(.tileTapped(.darkMode)) {
            $0.requestsInFlight = [.darkMode]
            $0.requestIDs = [.darkMode: requestID]
        }
        let updatedDarkMode = RemoteControlStatus(
            id: .darkMode,
            isAvailable: true,
            unavailableReason: nil,
            isOn: true,
            secondaryInformation: "On",
            isProcessing: false,
            revision: initialDarkMode.revision + 1,
            updatedAt: initialDarkMode.updatedAt
        )
        let result = RemoteActionResult(requestID: requestID, result: .success(updatedDarkMode))
        await store.receive(.actionResponse(.darkMode, requestID, .success(result))) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
            $0.statuses[.darkMode] = .init(value: updatedDarkMode, isStale: false)
        }

        #expect(store.state.requestsInFlight.isEmpty)
        #expect(store.state.statuses[.darkMode]?.value.isOn != initialDarkMode.isOn)
        #expect(store.state.statuses[.darkMode]?.value.isOn == true)
    }

    private func makeState(
        descriptor: RemoteControlDescriptor,
        status: RemoteControlStatus
    ) -> DashboardFeature.State {
        var state = DashboardFeature.State(
            pairedMacs: [mac],
            selectedMacID: mac.id,
            descriptors: [descriptor],
            statuses: [status.id: .init(value: status, isStale: false)],
            orderedSelectedIDs: [descriptor.id],
            requestsInFlight: [],
            connectionState: .authenticated
        )
        state.activeSessionID = UUID(uuidString: "00000000-0000-0000-0000-000000000400")!
        state.liveStatusControlIDs = [descriptor.id]
        return state
    }

    private func descriptor(
        id: RemoteControlID,
        title: String,
        behavior: RemoteControlDescriptor.Behavior,
        destructive: Bool = false
    ) -> RemoteControlDescriptor {
        .init(
            id: id,
            title: title,
            behavior: behavior,
            icon: .systemSymbol("switch.2"),
            isAvailable: true,
            unavailableReason: nil,
            isDestructive: destructive,
            supportsStatus: behavior != .button,
            supportsSecondaryInformation: false
        )
    }

    private func status(
        id: RemoteControlID,
        isOn: Bool?,
        revision: UInt64
    ) -> RemoteControlStatus {
        .init(
            id: id,
            isAvailable: true,
            unavailableReason: nil,
            isOn: isOn,
            secondaryInformation: nil,
            isProcessing: false,
            revision: revision,
            updatedAt: Date(timeIntervalSince1970: TimeInterval(revision))
        )
    }
}

actor DashboardSubscriptionRecorder {
    private(set) var values: [Set<RemoteControlID>] = []
    func record(_ value: Set<RemoteControlID>) { values.append(value) }
}

private actor DashboardActionRecorder {
    private(set) var invocations: [RemoteActionInvocation] = []
    var requests: [RemoteActionRequest] { invocations.map(\.request) }
    func send(_ invocation: RemoteActionInvocation) throws -> RemoteActionResult {
        invocations.append(invocation)
        return .init(requestID: invocation.request.requestID, result: .success(nil))
    }
}

private actor DashboardActionCancellationProbe {
    private var started = false
    private(set) var wasCancelled = false

    func send(_ invocation: RemoteActionInvocation) async throws -> RemoteActionResult {
        started = true
        do {
            try await Task.sleep(for: .seconds(60))
            return .init(requestID: invocation.request.requestID, result: .success(nil))
        } catch is CancellationError {
            wasCancelled = true
            throw CancellationError()
        }
    }

    func waitUntilStarted() async {
        while started == false { await Task.yield() }
    }

    func waitUntilCancelled() async {
        while wasCancelled == false { await Task.yield() }
    }

    func cancellationObserved() async -> Bool {
        for _ in 0..<100 where wasCancelled == false { await Task.yield() }
        return wasCancelled
    }
}
