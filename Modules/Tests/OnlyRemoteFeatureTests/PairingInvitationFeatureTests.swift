import ComposableArchitecture
import Foundation
import Network
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct PairingInvitationFeatureTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func invalidScanAllowsManualPairing() async {
        let local = DiscoveredMac(
            id: UUID(), displayName: "Studio",
            endpoint: .hostPort(host: "192.168.1.40", port: 47831), protocolVersion: .current
        )
        var state = PairingFeature.State()
        state.discoveredMacs = [local]
        let store = TestStore(initialState: state) {
            PairingFeature()
        } withDependencies: {
            $0.date.now = now
        }
        await store.send(.scanned("invalid")) { $0.issue = .invalidInvitation }
        #expect(store.state.invitation == nil)
        await store.send(.selectMac(local.id)) {
            $0.selectedMacID = local.id
            $0.issue = nil
        }
        await store.send(.codeChanged("23456789ABCD")) { $0.code = "23456789ABCD" }
        #expect(store.state.canPair)
    }

    @Test func directPairingWithoutBonjourUsesExistingTransactionAndClearsSecrets() async throws {
        let qr = try invitation()
        let text = try qr.encoded()
        var paired = PairedMac(id: qr.macID, displayName: qr.displayName, requiresPairing: false)
        paired.tailscaleEndpoint = qr.tailscale
        let prepared = PreparedPairing(
            transactionID: UUID(), mac: paired, catalog: .init(revision: 1, controls: [])
        )
        let attempts = LockIsolated(0)
        let store = TestStore(initialState: PairingFeature.State()) {
            PairingFeature()
        } withDependencies: {
            $0.date.now = now
            $0.remoteConnection.preparePairing = { mac, code, _ in
                attempts.withValue { $0 += 1 }
                #expect(mac.id == qr.macID)
                #expect(mac.lanEndpoint == qr.lan)
                #expect(mac.tailscaleEndpoint == qr.tailscale)
                #expect(code == qr.code)
                return prepared
            }
            $0.remoteConnection.finalizePairing = { id in
                #expect(id == prepared.transactionID)
                return prepared.mac
            }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.scanned(text))
        #expect(store.state.invitation == qr)
        #expect(store.state.selectedMacID == qr.macID)
        #expect(store.state.code == qr.code)
        #expect(store.state.canPair)
        await store.send(.pairTapped)
        await store.receive(.delegate(.paired(paired)))
        await store.finish()
        #expect(attempts.value == 1)
        #expect(store.state.invitation == nil)
        #expect(store.state.code.isEmpty)
    }

    @Test func disappearingBonjourAndDuplicateScansDoNotInterruptDirectPairing() async throws {
        let qr = try invitation()
        var state = PairingFeature.State()
        state.discoveredMacs = [DiscoveredMac(
            id: qr.macID, displayName: qr.displayName,
            endpoint: .hostPort(host: "192.168.1.40", port: 47831), protocolVersion: .current
        )]
        state.selectedMacID = qr.macID
        state.invitation = qr
        state.code = qr.code
        state.isPairing = true
        state.pairingTargetID = qr.macID
        let store = TestStore(initialState: state) { PairingFeature() }
        await store.send(.scanned(try invitation().encoded()))
        await store.send(.discovery(0, .removed(qr.macID))) {
            $0.discoveredMacs = []
        }
        #expect(store.state.isPairing)
        #expect(store.state.invitation == qr)
        #expect(store.state.selectedMacID == qr.macID)
    }

    @Test func backgroundClearsScannedSecretsAndRejectsLateScans() async throws {
        let text = try invitation().encoded()
        let store = TestStore(initialState: PairingFeature.State()) {
            PairingFeature()
        } withDependencies: {
            $0.date.now = now
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.scanned(text))
        try #require(store.state.invitation != nil)
        await store.send(.foregroundChanged(false))
        await store.send(.scanned(text))
        #expect(store.state.invitation == nil)
        #expect(store.state.code.isEmpty)
        #expect(store.state.canPair == false)
    }

    @Test func transportCancellationWithoutEffectCancellationAllowsRetry() async throws {
        let qr = try invitation()
        var state = PairingFeature.State()
        state.invitation = qr
        state.selectedMacID = qr.macID
        state.code = qr.code
        let store = TestStore(initialState: state) {
            PairingFeature()
        } withDependencies: {
            $0.date.now = now
            $0.remoteConnection.preparePairing = { _, _, _ in throw CancellationError() }
        }
        await store.send(.pairTapped) {
            $0.pairingGeneration = 1
            $0.pairingTargetID = qr.macID
            $0.isPairing = true
        }
        await store.receive(.prepared(1, qr.macID, .failure(.connectionFailed))) {
            $0.pairingTargetID = nil
            $0.isPairing = false
            $0.issue = .connectionFailed
        }
        #expect(store.state.canPair)
    }

    @Test func cameraFailureOffersSettingsWithoutStartingDiscovery() async {
        let opened = LockIsolated(false)
        let store = TestStore(initialState: PairingFeature.State()) {
            PairingFeature()
        } withDependencies: {
            $0.remoteSystemSettings.openAppSettings = { opened.setValue(true) }
        }
        await store.send(.cameraFailed) { $0.issue = .cameraUnavailable }
        await store.send(.openAppSettingsTapped).finish()
        #expect(opened.value)
    }

    @Test func expiredScanAndExpiredConfirmationNeverStartPairing() async throws {
        let qr = try invitation()
        let store = TestStore(initialState: PairingFeature.State()) {
            PairingFeature()
        } withDependencies: {
            $0.date.now = qr.expiresAt
        }
        await store.send(.scanned(try qr.encoded())) { $0.issue = .expired }
        var state = PairingFeature.State()
        state.invitation = qr
        state.code = qr.code
        state.selectedMacID = qr.macID
        let expired = TestStore(initialState: state) {
            PairingFeature()
        } withDependencies: {
            $0.date.now = qr.expiresAt
        }
        await expired.send(.pairTapped) {
            $0.issue = .expired
            $0.invitation = nil
            $0.code = ""
            $0.selectedMacID = nil
        }
    }

    private func invitation() throws -> RemotePairingInvitation {
        RemotePairingInvitation(
            macID: UUID(), displayName: "Studio", protocolVersion: .current,
            code: "23456789ABCD", expiresAt: now.addingTimeInterval(300),
            lan: try RemoteDirectEndpoint(host: "192.168.1.40", port: 47831),
            tailscale: try RemoteDirectEndpoint(host: "100.80.20.1", port: 47831)
        )
    }
}
