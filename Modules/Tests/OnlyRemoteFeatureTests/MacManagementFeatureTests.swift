import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct MacManagementFeatureTests {
    private let studio = PairedMac(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000911")!,
        displayName: "Studio",
        lastEndpointDescription: "studio.local",
        lastConnectedAt: Date(timeIntervalSince1970: 1_000),
        requiresPairing: false
    )

    @Test(arguments: ["100.80.20.1", "studio.example.ts.net"])
    func savesAndClearsFallbackWithoutChangingOtherMetadata(host: String) async throws {
        let endpoint = try RemoteDirectEndpoint(host: host, port: 47999)
        let persistence = RemotePersistenceClient.inMemory()
        try await persistence.savePairedMacs([studio])
        let store = TestStore(initialState: MacManagementFeature.State(mac: studio)) {
            MacManagementFeature()
        } withDependencies: {
            $0.remotePersistence = persistence
        }
        #expect(store.state.port == String(RemotePairingInvitation.defaultPort))
        await store.send(.hostChanged(host)) { $0.host = host }
        await store.send(.portChanged("47999")) { $0.port = "47999" }
        await store.send(.saveEndpointTapped) { $0.isSavingEndpoint = true }
        await store.receive(.endpointSaved(endpoint)) {
            $0.isSavingEndpoint = false
            $0.mac.tailscaleEndpoint = endpoint
        }
        await store.receive(.delegate(.endpointChanged(studio.id, endpoint)))
        #expect(try await persistence.loadPairedMacs() == [store.state.mac])

        await store.send(.hostChanged("")) { $0.host = "" }
        await store.send(.saveEndpointTapped) { $0.isSavingEndpoint = true }
        await store.receive(.endpointSaved(nil)) {
            $0.isSavingEndpoint = false
            $0.mac.tailscaleEndpoint = nil
            $0.port = String(RemotePairingInvitation.defaultPort)
        }
        await store.receive(.delegate(.endpointChanged(studio.id, nil)))
        #expect(try await persistence.loadPairedMacs() == [studio])
    }

    @Test(arguments: [("192.168.1.2", "123"), ("studio.ts.net.attacker.com", "123"),
                      ("100.100.1.1", "0"), ("100.100.1.1", "65536")])
    func invalidAddressNeverSaves(host: String, port: String) async {
        let store = TestStore(initialState: MacManagementFeature.State(mac: studio)) { MacManagementFeature() }
        await store.send(.hostChanged(host)) { $0.host = host }
        await store.send(.portChanged(port)) { $0.port = port }
        await store.send(.saveEndpointTapped) { $0.endpointIssue = .invalid }
        #expect(store.state.mac == studio)
    }

    @Test func failedSavePreservesStoredEndpointAndDraft() async throws {
        var paired = studio
        paired.tailscaleEndpoint = try RemoteDirectEndpoint(host: "100.80.20.1", port: 47999)
        let store = TestStore(initialState: MacManagementFeature.State(mac: paired)) {
            MacManagementFeature()
        } withDependencies: {
            $0.remotePersistence.updateTailscaleEndpoint = { _, _ in throw MacManagementTestError.failed }
        }
        #expect(store.state.host == "100.80.20.1")
        #expect(store.state.port == "47999")
        await store.send(.hostChanged("100.80.20.2")) { $0.host = "100.80.20.2" }
        await store.send(.saveEndpointTapped) { $0.isSavingEndpoint = true }
        await store.receive(.endpointSaveFailed) {
            $0.isSavingEndpoint = false
            $0.endpointIssue = .saveFailed
        }
        #expect(store.state.mac == paired)
        #expect(store.state.host == "100.80.20.2")
    }

    @Test func settingsPropagateOnlyTheChangedAddressToTheSelectedMac() async throws {
        let endpoint = try RemoteDirectEndpoint(host: "100.80.20.1", port: 47999)
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true)
        state.pairedMacs = [studio]
        state.selectedMacID = studio.id
        state.path.append(.globalSettings(.init(pairedMacs: [studio], selectedMacID: studio.id)))
        let pathID = try #require(state.path.ids.last)
        let target = studio.id
        await confirmation("Route refreshed") { refreshed in
            let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
                $0.remoteConnection.refreshTailscaleEndpoint = { id, address in
                    #expect(id == target)
                    #expect(address == endpoint)
                    refreshed()
                }
            }
            store.exhaustivity = .off
            await store.send(.path(.element(id: pathID, action: .globalSettings(.delegate(.endpointChanged(target, endpoint))))))
            await store.finish()
            #expect(store.state.pairedMacs[id: target]?.tailscaleEndpoint == endpoint)
            #expect(store.state.selectedMacID == target)
        }
    }

    @Test func reconnectUpdatesManagementStatusWithoutOverwritingDraft() throws {
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true)
        state.pairedMacs = [studio]
        state.selectedMacID = studio.id
        var settings = GlobalSettingsFeature.State(pairedMacs: [studio], selectedMacID: studio.id)
        settings.management = .init(mac: studio, connectionStatus: .offline(nil))
        settings.management?.host = "studio.example.ts.net"
        state.path.append(.globalSettings(settings))
        let id = try #require(state.path.ids.last)
        let feature = RemoteAppFeature()
        feature.updateConnectionStatus(.connecting, for: studio.id, state: &state)
        guard case let .globalSettings(connecting) = state.path[id: id] else {
            Issue.record("Missing global settings")
            return
        }
        #expect(connecting.management?.connectionStatus == .connecting)
        state.connectedMacIDs = [studio.id]
        feature.syncSettingsState(&state)
        guard case let .globalSettings(connected) = state.path[id: id] else {
            Issue.record("Missing global settings")
            return
        }
        #expect(connected.management?.connectionStatus == .connected)
        #expect(connected.management?.host == "studio.example.ts.net")
    }

    @Test func lateEndpointChangeDoesNotReselectAnotherMac() async throws {
        let endpoint = try RemoteDirectEndpoint(host: "100.80.20.1", port: 47999)
        let other = PairedMac(id: UUID(), displayName: "Other", requiresPairing: false)
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        await runtime.setForegrounded(false)
        await runtime.select(other)
        await runtime.refreshTailscaleEndpoint(studio.id, endpoint)
        #expect(await runtime.selected == other)
        await runtime.refreshTailscaleEndpoint(other.id, endpoint)
        #expect(await runtime.selected?.tailscaleEndpoint == endpoint)
        #expect(await runtime.connectionTask == nil)
    }

    @Test func forgetRequiresConfirmationAndMutatesOnlyAfterStorageSucceeds() async {
        let recorder = ForgetRecorder()
        let store = TestStore(initialState: MacManagementFeature.State(mac: studio)) {
            MacManagementFeature()
        } withDependencies: {
            $0.remoteConnection.forgetMac = { try await recorder.forget($0) }
            $0.remotePersistence.forgetMac = { _ in Issue.record("UI must not bypass the connection runtime mutation queue") }
        }

        await store.send(.forgetTapped) { $0.isForgetConfirmationPresented = true }
        await store.send(.confirmForgetTapped) {
            $0.isForgetConfirmationPresented = false; $0.isForgetting = true; $0.issue = nil
        }
        #expect(store.state.mac == studio)
        await store.receive(.forgetResponse(.success)) { $0.isForgetting = false }
        await store.receive(.delegate(.forgotten(studio.id)))
        #expect(await recorder.ids == [studio.id])
    }

    @Test func partialForgetFailureKeepsMacAndCanRetry() async {
        let recorder = ForgetRecorder(failFirst: true)
        let store = TestStore(initialState: MacManagementFeature.State(mac: studio)) {
            MacManagementFeature()
        } withDependencies: {
            $0.remoteConnection.forgetMac = { try await recorder.forget($0) }
        }

        await store.send(.confirmForgetTapped) { $0.isForgetting = true; $0.issue = nil }
        await store.receive(.forgetResponse(.failure)) { $0.isForgetting = false; $0.issue = .forgetFailed }
        await store.send(.retryForgetTapped) { $0.isForgetting = true; $0.issue = nil }
        await store.receive(.forgetResponse(.success)) { $0.isForgetting = false }
        await store.receive(.delegate(.forgotten(studio.id)))
        #expect(await recorder.ids == [studio.id, studio.id])
    }

    @Test func rePairDelegatesWithoutForgetting() async {
        let store = TestStore(initialState: MacManagementFeature.State(mac: studio)) { MacManagementFeature() }
        await store.send(.rePairTapped)
        await store.receive(.delegate(.rePair(studio.id)))
    }
}

private actor ForgetRecorder {
    private(set) var ids: [UUID] = []
    private var failFirst: Bool
    init(failFirst: Bool = false) { self.failFirst = failFirst }
    func forget(_ id: UUID) throws {
        ids.append(id)
        if failFirst { failFirst = false; throw MacManagementTestError.failed }
    }
}

private enum MacManagementTestError: Error { case failed }
