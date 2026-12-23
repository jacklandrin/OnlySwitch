import Darwin
import CryptoKit
import Foundation
import RemoteCore
import Security
import Testing
@testable import OnlyRemoteFeature

struct RemotePersistenceClientTests {
    private let firstMac = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let secondMac = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    @Test func pairingAgainKeepsFallbackUnlessReplacedOrForgotten() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let file = RemotePersistenceClient.fileBacked(store: harness.store, keychain: .testValue)
        let saved = try RemoteDirectEndpoint(host: "studio.example.ts.net", port: 47831)
        let replacement = try RemoteDirectEndpoint(host: "100.80.20.1", port: 47831)
        let verifier = Data(repeating: 1, count: 32)
        for persistence in [file, .inMemory()] {
            var existing = mac(id: firstMac, name: "Old")
            existing.tailscaleEndpoint = saved
            try await persistence.savePairedMacs([existing])

            var candidate = mac(id: firstMac, name: "New")
            let reused = try await persistence.preparePairingState(candidate, UUID(), verifier)
            #expect(reused.candidate.tailscaleEndpoint == saved)
            #expect(reused.candidate.displayName == "New")
            #expect(try await persistence.loadPairedMacs() == [reused.candidate])
            try await persistence.restorePairingState(reused)

            candidate.tailscaleEndpoint = replacement
            let changed = try await persistence.preparePairingState(candidate, UUID(), verifier)
            #expect(changed.candidate.tailscaleEndpoint == replacement)
            try await persistence.restorePairingState(changed)

            candidate.tailscaleEndpoint = nil
            try await persistence.markMacTombstoned(firstMac)
            let forgotten = try await persistence.preparePairingState(candidate, UUID(), verifier)
            #expect(forgotten.candidate.tailscaleEndpoint == nil)
        }
    }

    @Test func fallbackAddressMutationsPreserveOtherChangesAndRejectForgottenMacs() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let endpoint = try RemoteDirectEndpoint(host: "studio.example.ts.net", port: 47831)
        let first = mac(id: firstMac, name: "First")
        let second = mac(id: secondMac, name: "Second")
        let file = RemotePersistenceClient.fileBacked(store: harness.store, keychain: .testValue)
        for persistence in [file, .inMemory()] {
            try await persistence.savePairedMacs([first, second])
            try await persistence.updateRequiresPairing(firstMac, true)
            try await persistence.updateTailscaleEndpoint(firstMac, endpoint)
            var updated = first
            updated.requiresPairing = true
            updated.tailscaleEndpoint = endpoint
            #expect(try await persistence.loadPairedMacs() == [updated, second])
            try await persistence.markMacTombstoned(firstMac)
            await #expect(throws: (any Error).self) {
                try await persistence.updateTailscaleEndpoint(firstMac, nil)
            }
            #expect(await persistence.isMacTombstoned(firstMac))
            await #expect(throws: (any Error).self) {
                try await persistence.updateTailscaleEndpoint(UUID(), endpoint)
            }
        }
    }

    @Test func aphroditeSnapshotsStaySeparateAndForgettingMacRemovesOnlyItsTools() async throws {
        let persistence = RemotePersistenceClient.inMemory()
        let tool = try AphroditePersonalTool(id: UUID(), title: "Counter", html: "<html><body>Counter</body></html>", updatedAt: .distantPast)
        let first = AphroditeRemoteLibrarySnapshot(revision: 2, apps: [tool])
        let second = AphroditeRemoteLibrarySnapshot(revision: 3, apps: [])
        try await persistence.replaceAphroditeLibrary(firstMac, first)
        try await persistence.replaceAphroditeLibrary(secondMac, second)
        #expect(try await persistence.loadAphroditeLibrary(firstMac) == first)
        #expect(try await persistence.loadAphroditeLibrary(secondMac) == second)
        try await persistence.forgetMac(firstMac)
        #expect(try await persistence.loadAphroditeLibrary(firstMac) == nil)
        #expect(try await persistence.loadAphroditeLibrary(secondMac) == second)
    }

    @Test func olderAphroditeSnapshotCannotReplaceNewerContentAndEmptySnapshotUnsharesAll() async throws {
        let persistence = RemotePersistenceClient.inMemory()
        let tool = try AphroditePersonalTool(id: UUID(), title: "Counter", html: "<html><body>Counter</body></html>", updatedAt: .distantPast)
        let newest = AphroditeRemoteLibrarySnapshot(revision: 20, apps: [tool])
        try await persistence.replaceAphroditeLibrary(firstMac, newest)
        try await persistence.replaceAphroditeLibrary(firstMac, .init(revision: 19, apps: []))
        try await persistence.replaceAphroditeLibrary(firstMac, .init(revision: 20, apps: []))
        #expect(try await persistence.loadAphroditeLibrary(firstMac) == newest)
        let unshared = AphroditeRemoteLibrarySnapshot(revision: 21, apps: [])
        try await persistence.replaceAphroditeLibrary(firstMac, unshared)
        #expect(try await persistence.loadAphroditeLibrary(firstMac) == unshared)
    }

    @Test func systemMonitorLayoutsPersistPerMacAndForgettingOneMacRemovesOnlyItsLayout() async throws {
        let persistence = RemotePersistenceClient.inMemory()
        var firstLayout = MacSystemMonitorLayout.default(macID: firstMac)
        firstLayout.setVisible(.disk, isVisible: false)
        var secondLayout = MacSystemMonitorLayout.default(macID: secondMac)
        secondLayout.move(from: IndexSet(integer: 2), to: 0)

        try await persistence.saveSystemMonitorLayout(firstLayout)
        try await persistence.saveSystemMonitorLayout(secondLayout)

        #expect(try await persistence.loadSystemMonitorLayout(firstMac) == firstLayout)
        #expect(try await persistence.loadSystemMonitorLayout(secondMac) == secondLayout)

        try await persistence.forgetMac(firstMac)

        #expect(try await persistence.loadSystemMonitorLayout(firstMac) == nil)
        #expect(try await persistence.loadSystemMonitorLayout(secondMac) == secondLayout)
    }

    @Test func preparedEnvelopePersistsOnlyCredentialDigestAndDurableAdoptionPhase() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let candidate = mac(id: secondMac, name: "Candidate")
        let transactionID = UUID()
        let rawCredential = Data((0..<32).map(UInt8.init))
        let verifier = Data(SHA256.hash(data: rawCredential))

        _ = try await harness.store.preparePairingState(
            candidate,
            transactionID: transactionID,
            credentialVerifier: verifier
        )
        var record = try #require(try await harness.store.loadPreparedPairingState())
        #expect(record.phase == .prepared)
        #expect(record.candidateCredentialVerifier == verifier)
        let bytes = try Data(contentsOf: harness.envelopeURL)
        #expect(bytes.range(of: rawCredential) == nil)
        #expect(try JSONDecoder().decode(RemotePersistentStateEnvelope.self, from: bytes)
            .preparedPairing?.candidateCredentialVerifier == verifier)

        try await harness.store.adoptPreparedPairingState(transactionID)
        record = try #require(try await harness.store.loadPreparedPairingState())
        #expect(record.phase == .adopted)
    }

    @Test func loadingLegacyRawCredentialEnvelopeAtomicallyRewritesVerifierOnly() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let candidate = mac(id: secondMac, name: "Candidate")
        let transactionID = UUID()
        let rawCredential = Data((0..<32).map(UInt8.init))
        _ = try await harness.store.preparePairingState(
            candidate,
            transactionID: transactionID,
            credentialVerifier: RemoteKeychainClient.credentialVerifier(rawCredential)
        )
        var json = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: harness.envelopeURL)) as? [String: Any]
        )
        var prepared = try #require(json["preparedPairing"] as? [String: Any])
        prepared.removeValue(forKey: "candidateCredentialVerifier")
        prepared["candidateCredentialIdentity"] = rawCredential.base64EncodedString()
        json["preparedPairing"] = prepared
        try JSONSerialization.data(withJSONObject: json).write(to: harness.envelopeURL, options: .atomic)

        let loaded = try await harness.store.loadEnvelope()

        #expect(loaded.preparedPairing?.candidateCredentialVerifier == RemoteKeychainClient.credentialVerifier(rawCredential))
        let rewritten = try Data(contentsOf: harness.envelopeURL)
        let rewrittenText = try #require(String(data: rewritten, encoding: .utf8))
        #expect(rewrittenText.contains("candidateCredentialIdentity") == false)
        #expect(rewrittenText.contains(rawCredential.base64EncodedString()) == false)
        #expect(rewrittenText.contains("candidateCredentialVerifier"))
    }

    @Test func provisionalCredentialSurvivesClientRecreationAndPromotesWithoutReplacingCommittedDuringPrepare() async throws {
        let keychain = RemoteKeychainClient.inMemory()
        let transactionID = UUID()
        let old = Data(repeating: 1, count: 32)
        let candidate = Data(repeating: 2, count: 32)
        let verifier = Data(SHA256.hash(data: candidate))
        try await keychain.saveCredential(firstMac, old)

        try await keychain.saveProvisionalCredential(transactionID, candidate)
        #expect(try await keychain.loadCredential(firstMac) == old)
        #expect(try await keychain.loadProvisionalCredential(transactionID) == candidate)

        #expect(try await keychain.promoteProvisionalCredential(transactionID, firstMac, verifier))
        #expect(try await keychain.loadCredential(firstMac) == candidate)
        #expect(try await keychain.loadProvisionalCredential(transactionID) == nil)
        #expect(try await keychain.promoteProvisionalCredential(transactionID, firstMac, verifier))
    }

    @Test func promotionRejectsConditionalDeleteOwnershipRaceAndRetriesIdempotently() async throws {
        let transactionID = UUID()
        let credential = Data(repeating: 44, count: 32)
        let verifier = RemoteKeychainClient.credentialVerifier(credential)
        let operations = PromotionRaceOperations(transactionID: transactionID, credential: credential)
        let keychain = RemoteKeychainClient.live(operations: operations.operations)

        #expect(try await keychain.promoteProvisionalCredential(transactionID, firstMac, verifier) == false)
        #expect(try await keychain.loadCredential(firstMac) == credential)
        await operations.removeRacedProvisional()
        #expect(try await keychain.promoteProvisionalCredential(transactionID, firstMac, verifier))
    }

    @Test func legacyStateMigratesIntoOneEnvelope() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let mac = PairedMac(
            id: firstMac,
            displayName: "Studio",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )
        harness.defaults.set(try JSONEncoder().encode([mac]), forKey: "pairedMacs")
        harness.defaults.set(mac.id.uuidString, forKey: "selectedMacID")
        harness.defaults.set(true, forKey: RemotePersistenceClient.initialSetupCompletedKey)

        let envelope = try await harness.store.loadEnvelope()

        #expect(envelope.version == 1)
        #expect(envelope.pairedMacs == [mac])
        #expect(envelope.selectedMacID == mac.id)
        #expect(envelope.hasCompletedInitialSetup)
        #expect(try Data(contentsOf: harness.envelopeURL).isEmpty == false)
        #expect(harness.defaults.integer(forKey: "remoteStateEnvelopeMigrationVersion") == 1)
    }

    @Test func failedLegacyMigrationPreservesSourceAndCanRetry() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let mac = PairedMac(
            id: firstMac,
            displayName: "Studio",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )
        let legacyData = try JSONEncoder().encode([mac])
        harness.defaults.set(legacyData, forKey: "pairedMacs")
        harness.defaults.set(mac.id.uuidString, forKey: "selectedMacID")
        harness.failNextReplacement()

        await #expect(throws: (any Error).self) {
            try await harness.store.loadEnvelope()
        }
        #expect(harness.defaults.data(forKey: "pairedMacs") == legacyData)
        #expect(harness.defaults.string(forKey: "selectedMacID") == mac.id.uuidString)
        #expect(harness.defaults.integer(forKey: "remoteStateEnvelopeMigrationVersion") == 0)
        #expect(FileManager.default.fileExists(atPath: harness.envelopeURL.path) == false)

        let envelope = try await harness.store.loadEnvelope()
        #expect(envelope.pairedMacs == [mac])
        #expect(envelope.selectedMacID == mac.id)
        #expect(harness.defaults.integer(forKey: "remoteStateEnvelopeMigrationVersion") == 1)
    }

    @Test func pairingPrepareAndRestoreAreSingleAtomicReplacements() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let old = PairedMac(
            id: firstMac,
            displayName: "Old",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )
        let candidate = PairedMac(
            id: secondMac,
            displayName: "New",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )
        try await harness.store.saveEnvelope(.init(
            pairedMacs: [old],
            selectedMacID: old.id,
            hasCompletedInitialSetup: true
        ))
        let bytesBeforePrepare = try Data(contentsOf: harness.envelopeURL)
        harness.failNextReplacement()

        await #expect(throws: (any Error).self) {
            try await harness.store.preparePairingState(
                candidate,
                transactionID: UUID(),
                credentialIdentity: Data(repeating: 8, count: 32)
            )
        }
        #expect(try Data(contentsOf: harness.envelopeURL) == bytesBeforePrepare)

        let prepared = try await harness.store.preparePairingState(
            candidate,
            transactionID: UUID(),
            credentialIdentity: Data(repeating: 8, count: 32)
        )
        #expect(try await harness.store.loadEnvelope().selectedMacID == candidate.id)
        let bytesBeforeRestore = try Data(contentsOf: harness.envelopeURL)
        harness.failNextReplacement()
        await #expect(throws: (any Error).self) {
            try await harness.store.restorePairingState(prepared)
        }
        #expect(try Data(contentsOf: harness.envelopeURL) == bytesBeforeRestore)

        try await harness.store.restorePairingState(prepared)
        let restored = try await harness.store.loadEnvelope()
        #expect(restored.selectedMacID == old.id)
        #expect(restored.pairedMacs == [old])
        #expect(restored.preparedPairing == nil)
    }

    @Test func pairingFinalizeIsOneAtomicReplacement() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let candidate = PairedMac(
            id: secondMac,
            displayName: "New",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )
        let transactionID = UUID()
        _ = try await harness.store.preparePairingState(
            candidate,
            transactionID: transactionID,
            credentialIdentity: Data(repeating: 9, count: 32)
        )
        let bytesBeforeFinalize = try Data(contentsOf: harness.envelopeURL)
        harness.failNextReplacement()

        await #expect(throws: (any Error).self) {
            try await harness.store.finalizePairingState(transactionID)
        }
        #expect(try Data(contentsOf: harness.envelopeURL) == bytesBeforeFinalize)

        try await harness.store.finalizePairingState(transactionID)
        let finalized = try await harness.store.loadEnvelope()
        #expect(finalized.selectedMacID == candidate.id)
        #expect(finalized.pairedMacs == [candidate])
        #expect(finalized.preparedPairing == nil)
    }

    @Test func restoreRejectsCallerRecordThatDiffersFromPersistedPrepare() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let candidate = mac(id: secondMac, name: "Candidate")
        let prepared = try await harness.store.preparePairingState(
            candidate,
            transactionID: UUID(),
            credentialIdentity: Data(repeating: 4, count: 32)
        )
        let forged = PreparedPairingPersistenceRecord(
            transactionID: prepared.transactionID,
            candidate: prepared.candidate,
            candidateCredentialIdentity: prepared.candidateCredentialIdentity,
            previous: .init(
                pairedMacs: [mac(id: firstMac, name: "Forged")],
                selectedMacID: firstMac,
                hasCompletedInitialSetup: true,
                tombstonedMacIDs: []
            )
        )
        let bytesBefore = try Data(contentsOf: harness.envelopeURL)

        await #expect(throws: (any Error).self) {
            try await harness.store.restorePairingState(forged)
        }
        #expect(try Data(contentsOf: harness.envelopeURL) == bytesBefore)
        #expect(try await harness.store.loadEnvelope().preparedPairing == prepared)
    }

    @Test func restorePreservesOtherMacAndSetupMutationsAfterPrepare() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let original = mac(id: firstMac, name: "Original")
        let otherID = UUID()
        let other = mac(id: otherID, name: "Other")
        let candidate = mac(id: secondMac, name: "Candidate")
        try await harness.store.saveEnvelope(.init(
            pairedMacs: [original, other],
            selectedMacID: original.id,
            hasCompletedInitialSetup: false
        ))
        let prepared = try await harness.store.preparePairingState(
            candidate,
            transactionID: UUID(),
            credentialIdentity: Data(repeating: 5, count: 32)
        )

        try await harness.store.updateEndpoint(otherID, description: "updated.local", connectedAt: .now)
        try await harness.store.saveInitialSetupCompleted(true)
        try await harness.store.restorePairingState(prepared)

        let restored = try await harness.store.loadEnvelope()
        #expect(restored.pairedMacs.first(where: { $0.id == otherID })?.lastEndpointDescription == "updated.local")
        #expect(restored.pairedMacs.contains(original))
        #expect(restored.pairedMacs.contains(where: { $0.id == candidate.id }) == false)
        #expect(restored.selectedMacID == original.id)
        #expect(restored.hasCompletedInitialSetup)
        #expect(RemotePersistenceClient.initialSetupSeed(defaults: harness.defaults))
    }

    @Test func restorePreservesPostPrepareForgetAndTombstone() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let original = mac(id: firstMac, name: "Original")
        let forgottenID = UUID()
        let forgotten = mac(id: forgottenID, name: "Forgotten")
        let candidate = mac(id: secondMac, name: "Candidate")
        try await harness.store.saveEnvelope(.init(
            pairedMacs: [original, forgotten],
            selectedMacID: original.id,
            hasCompletedInitialSetup: false
        ))
        let prepared = try await harness.store.preparePairingState(
            candidate,
            transactionID: UUID(),
            credentialIdentity: Data(repeating: 6, count: 32)
        )

        try await harness.store.markTombstoned(forgottenID)
        try await harness.store.removePreferences(forgottenID)
        try await harness.store.restorePairingState(prepared)

        let restored = try await harness.store.loadEnvelope()
        #expect(restored.pairedMacs.contains(where: { $0.id == forgottenID }) == false)
        #expect(restored.tombstonedMacIDs.contains(forgottenID))
        #expect(restored.pairedMacs.contains(original))
        #expect(restored.selectedMacID == original.id)
    }

    @Test func missingMigratedEnvelopeFailsClosedWithoutLegacyResurrection() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let stale = mac(id: firstMac, name: "Stale")
        harness.defaults.set(try JSONEncoder().encode([stale]), forKey: "pairedMacs")
        _ = try await harness.store.loadEnvelope()
        try FileManager.default.removeItem(at: harness.envelopeURL)

        await #expect(throws: (any Error).self) {
            try await harness.store.loadEnvelope()
        }
        let client = RemotePersistenceClient.fileBacked(store: harness.store, keychain: .inMemory())
        #expect(await client.isMacTombstoned(stale.id))
        await #expect(throws: (any Error).self) {
            try await client.loadPairedMacs()
        }
    }

    @Test func idempotentPrepareRetrySkipsReplacement() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let candidate = mac(id: secondMac, name: "Candidate")
        let transactionID = UUID()
        let credential = Data(repeating: 7, count: 32)
        let prepared = try await harness.store.preparePairingState(
            candidate,
            transactionID: transactionID,
            credentialIdentity: credential
        )
        harness.failNextReplacement()

        let retry = try await harness.store.preparePairingState(
            candidate,
            transactionID: transactionID,
            credentialIdentity: credential
        )
        #expect(retry == prepared)
    }

    @Test func idempotentFinalizeAndRestoreRetriesSkipReplacement() async throws {
        let finalizeHarness = try AtomicEnvelopeHarness.make()
        let candidate = mac(id: secondMac, name: "Candidate")
        let transactionID = UUID()
        _ = try await finalizeHarness.store.preparePairingState(
            candidate,
            transactionID: transactionID,
            credentialIdentity: Data(repeating: 8, count: 32)
        )
        try await finalizeHarness.store.finalizePairingState(transactionID)
        finalizeHarness.failNextReplacement()
        try await finalizeHarness.store.finalizePairingState(transactionID)

        let restoreHarness = try AtomicEnvelopeHarness.make()
        let prepared = try await restoreHarness.store.preparePairingState(
            candidate,
            transactionID: UUID(),
            credentialIdentity: Data(repeating: 9, count: 32)
        )
        try await restoreHarness.store.restorePairingState(prepared)
        restoreHarness.failNextReplacement()
        try await restoreHarness.store.restorePairingState(prepared)
    }

    @Test func restorePreservesSelectionExplicitlyChangedAfterPrepare() async throws {
        let harness = try AtomicEnvelopeHarness.make()
        let original = mac(id: firstMac, name: "Original")
        let candidate = mac(id: secondMac, name: "Candidate")
        let laterSelection = mac(id: UUID(), name: "Later")
        try await harness.store.saveEnvelope(.init(
            pairedMacs: [original, laterSelection],
            selectedMacID: original.id,
            hasCompletedInitialSetup: false
        ))
        let prepared = try await harness.store.preparePairingState(
            candidate,
            transactionID: UUID(),
            credentialIdentity: Data(repeating: 10, count: 32)
        )
        try await harness.store.saveSelectedMacID(laterSelection.id)

        try await harness.store.restorePairingState(prepared)

        #expect(try await harness.store.loadEnvelope().selectedMacID == laterSelection.id)
    }

    @Test func directorySyncFailureAfterRenameKeepsExactNewEnvelope() async throws {
        let suite = "DirectorySyncFailure-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let failure = AtomicReplacementFailure()
        let store = RemoteFilePersistenceStore(
            defaults: defaults,
            rootURL: rootURL,
            synchronizeEnvelopeDirectory: { _ in try failure.check() }
        )
        let envelopeURL = rootURL.appendingPathComponent("state-envelope-v1.json")
        let initial = RemotePersistentStateEnvelope(
            pairedMacs: [mac(id: firstMac, name: "Initial")],
            selectedMacID: firstMac,
            hasCompletedInitialSetup: false
        )
        try await store.saveEnvelope(initial)
        let priorBytes = try Data(contentsOf: envelopeURL)
        let updated = RemotePersistentStateEnvelope(
            pairedMacs: [mac(id: secondMac, name: "Updated")],
            selectedMacID: secondMac,
            hasCompletedInitialSetup: true
        )
        failure.failNext()

        await #expect(throws: (any Error).self) {
            try await store.saveEnvelope(updated)
        }

        let newBytes = try Data(contentsOf: envelopeURL)
        #expect(newBytes != priorBytes)
        #expect(try JSONDecoder().decode(RemotePersistentStateEnvelope.self, from: newBytes) == updated)
        #expect(RemotePersistenceClient.initialSetupSeed(defaults: UserDefaults(suiteName: suite)!))
    }

    @Test func firstSaveSynchronizesNewRootParentBeforeEnvelopeDirectory() async throws {
        let suite = "FirstSaveDirectorySync-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let recorder = DirectorySynchronizationRecorder()
        let store = RemoteFilePersistenceStore(
            defaults: defaults,
            rootURL: rootURL,
            synchronizeEnvelopeDirectory: recorder.synchronize
        )

        try await store.saveEnvelope(.init(
            pairedMacs: [],
            selectedMacID: nil,
            hasCompletedInitialSetup: false
        ))

        #expect(recorder.urls == [rootURL.deletingLastPathComponent(), rootURL])
    }

    @Test func failedNewRootParentSyncDoesNotPublishEnvelopeAndRetriesParentSync() async throws {
        let suite = "FailedParentDirectorySync-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let recorder = DirectorySynchronizationRecorder(failFirstParentOf: rootURL)
        let store = RemoteFilePersistenceStore(
            defaults: defaults,
            rootURL: rootURL,
            synchronizeEnvelopeDirectory: recorder.synchronize
        )
        let envelope = RemotePersistentStateEnvelope(
            pairedMacs: [],
            selectedMacID: nil,
            hasCompletedInitialSetup: false
        )
        let envelopeURL = rootURL.appendingPathComponent("state-envelope-v1.json")

        await #expect(throws: DirectorySynchronizationTestError.failed) {
            try await store.saveEnvelope(envelope)
        }
        #expect(FileManager.default.fileExists(atPath: envelopeURL.path) == false)

        try await store.saveEnvelope(envelope)
        #expect(recorder.urls == [
            rootURL.deletingLastPathComponent(),
            rootURL.deletingLastPathComponent(),
            rootURL,
        ])
    }

    @Test func migrationRootSyncFailureRetriesEnvelopeWithoutLegacyResurrection() async throws {
        let suite = "MigrationRootSyncFailure-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let original = mac(id: firstMac, name: "Original")
        let stale = mac(id: secondMac, name: "Stale")
        defaults.set(try JSONEncoder().encode([original]), forKey: "pairedMacs")
        let recorder = DirectorySynchronizationRecorder(failFirstRoot: rootURL)
        let store = RemoteFilePersistenceStore(
            defaults: defaults,
            rootURL: rootURL,
            synchronizeEnvelopeDirectory: recorder.synchronize
        )
        let envelopeURL = rootURL.appendingPathComponent("state-envelope-v1.json")

        await #expect(throws: DirectorySynchronizationTestError.failed) {
            try await store.loadEnvelope()
        }
        let bytesAfterRename = try Data(contentsOf: envelopeURL)
        let persistedDefaults = try #require(UserDefaults(suiteName: suite))
        #expect(persistedDefaults.integer(forKey: "remoteStateEnvelopeMigrationVersion") == 0)
        persistedDefaults.set(try JSONEncoder().encode([stale]), forKey: "pairedMacs")

        let recovered = try await store.loadEnvelope()

        #expect(recovered.pairedMacs == [original])
        #expect(try Data(contentsOf: envelopeURL) == bytesAfterRename)
        #expect(persistedDefaults.integer(forKey: "remoteStateEnvelopeMigrationVersion") == 1)
        #expect(recorder.urls == [
            rootURL.deletingLastPathComponent(),
            rootURL,
            rootURL,
        ])
    }

    @Test func initialSetupCompletionRoundTripsWithoutAmbientDefaults() async throws {
        let client = RemotePersistenceClient.inMemory()
        #expect(try await client.loadInitialSetupCompleted() == false)
        try await client.saveInitialSetupCompleted(true)
        #expect(try await client.loadInitialSetupCompleted())
    }

    @Test func synchronousLaunchSeedUsesInjectedDefaults() throws {
        let suite = "InitialSetupSeed-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(RemotePersistenceClient.initialSetupSeed(defaults: defaults) == false)
        defaults.set(true, forKey: RemotePersistenceClient.initialSetupCompletedKey)
        #expect(RemotePersistenceClient.initialSetupSeed(defaults: defaults))
    }

    @Test func layoutsRemainIndependentPerMac() async throws {
        let client = RemotePersistenceClient.inMemory()
        try await client.saveLayout(.init(macID: firstMac, selectedControlIDs: [.darkMode], order: [.darkMode]))
        try await client.saveLayout(.init(macID: secondMac, selectedControlIDs: [.mute], order: [.mute]))

        #expect(try await client.loadLayout(firstMac)?.selectedControlIDs == [.darkMode])
        #expect(try await client.loadLayout(secondMac)?.selectedControlIDs == [.mute])
    }

    @Test func tombstoneRejectsLateWritesUntilPairCommitAtomicallyClearsIt() async throws {
        let client = RemotePersistenceClient.inMemory()
        let old = PairedMac(id: firstMac, displayName: "Old", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        let replacement = PairedMac(id: firstMac, displayName: "New", lastEndpointDescription: nil, lastConnectedAt: .now, requiresPairing: false)
        try await client.upsertPairedMac(old)
        try await client.markMacTombstoned(firstMac)

        try await client.saveLayout(.init(macID: firstMac, selectedControlIDs: [.mute], order: [.mute]))
        try await client.saveCatalog(firstMac, 9, [])
        try await client.mergeStatus(firstMac, status(id: .mute, isOn: true, revision: 9))
        try await client.upsertPairedMac(old)

        #expect(try await client.loadLayout(firstMac) == nil)
        #expect(try await client.loadCatalog(firstMac) == nil)
        #expect(try await client.loadStatuses(firstMac) == nil)
        #expect(try await client.loadPairedMacs() == [old])

        try await client.commitPairing(replacement)
        try await client.saveLayout(.init(macID: firstMac, selectedControlIDs: [.mute], order: [.mute]))
        #expect(try await client.loadPairedMacs() == [replacement])
        #expect(try await client.loadLayout(firstMac)?.order == [.mute])
    }

    @Test func pairingTransactionAtomicallySelectsCandidateAndRestoresPreviousSelection() async throws {
        let client = RemotePersistenceClient.inMemory()
        let first = PairedMac(id: firstMac, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        let second = PairedMac(id: secondMac, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        try await client.commitPairing(first)
        try await client.saveSelectedMacID(firstMac)

        let snapshot = try await client.commitPairingAndSelect(second)
        #expect(snapshot.previousSelectedMacID == firstMac)
        #expect(try await client.loadSelectedMacID() == secondMac)
        #expect(Set(try await client.loadPairedMacs().map(\.id)) == [firstMac, secondMac])

        try await client.restorePairingSnapshot(secondMac, snapshot)
        #expect(try await client.loadSelectedMacID() == firstMac)
        #expect(try await client.loadPairedMacs() == [first])
    }

    @Test func pairingTransactionRollbackRestoresCandidateTombstone() async throws {
        let client = RemotePersistenceClient.inMemory()
        let candidate = PairedMac(id: secondMac, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        try await client.markMacTombstoned(secondMac)

        let snapshot = try await client.commitPairingAndSelect(candidate)
        #expect(await client.isMacTombstoned(secondMac) == false)
        try await client.restorePairingSnapshot(secondMac, snapshot)

        #expect(await client.isMacTombstoned(secondMac))
        #expect(try await client.loadPairedMacs().isEmpty)
        #expect(try await client.loadSelectedMacID() == nil)
    }

    @Test func fileBackedTombstonePreventsLateCacheWritesFromRecreatingMacDirectory() async throws {
        let suite = "RemotePersistenceTombstoneTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RemoteFilePersistenceStore(defaultsSuiteName: suite, rootURL: root)
        let client = RemotePersistenceClient.fileBacked(store: store, keychain: .inMemory())
        let directory = root.appendingPathComponent(firstMac.uuidString.lowercased(), isDirectory: true)

        try await client.markMacTombstoned(firstMac)
        try await client.saveLayout(.init(macID: firstMac, selectedControlIDs: [.mute], order: [.mute]))
        try await client.saveCatalog(firstMac, 4, [])
        try await client.saveStatuses(firstMac, [status(id: .mute, isOn: true, revision: 4)])
        try await client.mergeStatus(firstMac, status(id: .mute, isOn: false, revision: 5))

        #expect(FileManager.default.fileExists(atPath: directory.path) == false)
        #expect(try await client.loadLayout(firstMac) == nil)
        #expect(try await client.loadCatalog(firstMac) == nil)
        #expect(try await client.loadStatuses(firstMac) == nil)
    }

    @Test func forgettingOneMacPreservesOtherMacData() async throws {
        let client = RemotePersistenceClient.inMemory()
        try await client.savePairedMacs([
            .init(id: firstMac, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false),
            .init(id: secondMac, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false),
        ])
        try await client.saveLayout(.init(macID: firstMac, selectedControlIDs: [.darkMode], order: [.darkMode]))
        try await client.saveLayout(.init(macID: secondMac, selectedControlIDs: [.mute], order: [.mute]))
        try await client.saveSelectedMacID(firstMac)

        try await client.forgetMac(firstMac)

        #expect(try await client.loadPairedMacs().map(\.id) == [secondMac])
        #expect(try await client.loadLayout(firstMac) == nil)
        #expect(try await client.loadLayout(secondMac)?.selectedControlIDs == [.mute])
        #expect(try await client.loadSelectedMacID() == nil)
    }

    @Test func keychainRejectsCredentialsThatAreNotThirtyTwoBytes() async {
        let keychain = RemoteKeychainClient.inMemory()

        await #expect(throws: RemoteKeychainClient.Error.invalidCredentialLength) {
            try await keychain.saveCredential(firstMac, Data(repeating: 7, count: 31))
        }
        let stored = try? await keychain.loadCredential(firstMac)
        #expect(stored == nil)
    }

    @Test func keychainUpdateFailureNeverDeletesExistingCredential() async {
        let recorder = KeychainOperationRecorder(stored: Data(repeating: 1, count: 32), updateStatus: errSecInteractionNotAllowed)
        let client = RemoteKeychainClient.live(operations: recorder.operations)

        await #expect(throws: RemoteKeychainClient.Error.status(errSecInteractionNotAllowed)) {
            try await client.saveCredential(firstMac, Data(repeating: 2, count: 32))
        }

        #expect(await recorder.stored == Data(repeating: 1, count: 32))
        #expect(await recorder.addCount == 0)
        #expect(await recorder.deleteCount == 0)
    }

    @Test func keychainAddFailureAfterItemNotFoundDoesNotDelete() async {
        let recorder = KeychainOperationRecorder(stored: nil, updateStatus: errSecItemNotFound, addStatus: errSecNotAvailable)
        let client = RemoteKeychainClient.live(operations: recorder.operations)

        await #expect(throws: RemoteKeychainClient.Error.status(errSecNotAvailable)) {
            try await client.saveCredential(firstMac, Data(repeating: 2, count: 32))
        }

        #expect(await recorder.stored == nil)
        #expect(await recorder.addCount == 1)
        #expect(await recorder.deleteCount == 0)
    }

    @Test func conditionalCredentialDeletePreservesReplacement() async throws {
        let keychain = RemoteKeychainClient.inMemory()
        let oldCredential = Data(repeating: 1, count: 32)
        let replacement = Data(repeating: 2, count: 32)
        try await keychain.saveCredential(firstMac, replacement)

        #expect(try await keychain.deleteCredentialIfMatches(firstMac, oldCredential) == false)
        #expect(try await keychain.loadCredential(firstMac) == replacement)
        #expect(try await keychain.deleteCredentialIfMatches(firstMac, replacement))
        #expect(try await keychain.loadCredential(firstMac) == nil)
    }

    @Test func statusMergePreservesOtherStatusesAndCatalogRevision() async throws {
        let client = RemotePersistenceClient.inMemory()
        let descriptor = RemoteControlDescriptor(
            id: .darkMode,
            title: "Dark Mode",
            behavior: .switch,
            icon: .systemSymbol("moon"),
            isAvailable: true,
            unavailableReason: nil,
            isDestructive: false,
            supportsStatus: true,
            supportsSecondaryInformation: false
        )
        let oldDarkMode = status(id: .darkMode, isOn: false, revision: 1)
        let mute = status(id: .mute, isOn: true, revision: 1)
        let newDarkMode = status(id: .darkMode, isOn: true, revision: 2)
        try await client.saveCatalog(firstMac, 17, [descriptor])
        try await client.saveStatuses(firstMac, [oldDarkMode, mute])

        try await client.mergeStatus(firstMac, newDarkMode)

        #expect(try await client.loadCatalog(firstMac)?.revision == 17)
        let statuses = try #require(try await client.loadStatuses(firstMac))
        #expect(Set(statuses.map(\.id)) == [.darkMode, .mute])
        #expect(statuses.first(where: { $0.id == .darkMode })?.revision == 2)
        #expect(statuses.first(where: { $0.id == .mute })?.isOn == true)
    }

    @Test func olderStatusRevisionCannotOverwriteNewerCache() async throws {
        let client = RemotePersistenceClient.inMemory()
        try await client.mergeStatus(firstMac, status(id: .darkMode, isOn: true, revision: 9))

        try await client.mergeStatus(firstMac, status(id: .darkMode, isOn: false, revision: 8))

        let cached = try #require(try await client.loadStatuses(firstMac)?.first)
        #expect(cached.revision == 9)
        #expect(cached.isOn == true)
    }

    @Test func digestOnlyMediaStatusKeepsCachedArtworkBytes() async throws {
        func radio(revision: UInt64, digest: String, data: Data?) -> RemoteControlStatus {
            .init(id: .radioPlayer, isAvailable: true, unavailableReason: nil, isOn: true, secondaryInformation: nil,
                  isProcessing: false, revision: revision, updatedAt: Date(timeIntervalSince1970: TimeInterval(revision)),
                  media: .init(title: "Jazz", subtitle: nil, isPlaying: true, commands: [.playPause], access: .notRequired,
                               artwork: .init(digest: digest, data: data)))
        }
        let bytes = Data([1, 2, 3])
        let rootURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }
        let suite = "MediaArtworkMerge-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let fileStore = RemoteFilePersistenceStore(defaultsSuiteName: suite, rootURL: rootURL)
        try await fileStore.mergeStatus(radio(revision: 1, digest: "a", data: bytes), macID: firstMac)
        try await fileStore.mergeStatus(radio(revision: 2, digest: "a", data: nil), macID: firstMac)
        let fileCached = try #require(try await fileStore.load([RemoteControlStatus].self, macID: firstMac, name: "statuses.json")?.first)
        #expect(fileCached.revision == 2)
        #expect(fileCached.media?.artwork == RemoteMediaArtwork(digest: "a", data: bytes))
        try await fileStore.mergeStatus(radio(revision: 3, digest: "b", data: nil), macID: firstMac)
        let changed = try #require(try await fileStore.load([RemoteControlStatus].self, macID: firstMac, name: "statuses.json")?.first)
        #expect(changed.media?.artwork == RemoteMediaArtwork(digest: "b", data: nil))

        let client = RemotePersistenceClient.inMemory()
        try await client.mergeStatus(firstMac, radio(revision: 1, digest: "a", data: bytes))
        try await client.mergeStatus(firstMac, radio(revision: 2, digest: "a", data: nil))
        let memoryCached = try #require(try await client.loadStatuses(firstMac)?.first)
        #expect(memoryCached.revision == 2)
        #expect(memoryCached.media?.artwork == RemoteMediaArtwork(digest: "a", data: bytes))
    }

    @Test func olderStatusSnapshotCannotOverwriteNewerCachedRevision() async throws {
        let client = RemotePersistenceClient.inMemory()
        try await client.saveStatuses(firstMac, [status(id: .darkMode, isOn: true, revision: 12)])

        try await client.saveStatuses(firstMac, [status(id: .darkMode, isOn: false, revision: 11)])

        let cached = try #require(try await client.loadStatuses(firstMac)?.first)
        #expect(cached.revision == 12)
        #expect(cached.isOn == true)
    }

    @Test func newSessionSnapshotReplacesHigherRevisionCache() async throws {
        let client = RemotePersistenceClient.inMemory()
        try await client.saveStatuses(firstMac, [status(id: .darkMode, isOn: false, revision: 99)])

        try await client.replaceStatusSnapshot(firstMac, [status(id: .darkMode, isOn: true, revision: 1)])

        let cached = try #require(try await client.loadStatuses(firstMac)?.first)
        #expect(cached.revision == 1)
        #expect(cached.isOn == true)
    }

    @Test func sharedStoreAtomicUpsertsDoNotClobberDifferentMacs() async throws {
        let suite = "RemotePersistenceAtomicTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RemoteFilePersistenceStore(defaultsSuiteName: suite, rootURL: root)
        let firstClient = RemotePersistenceClient.fileBacked(store: store, keychain: .inMemory())
        let secondClient = RemotePersistenceClient.fileBacked(store: store, keychain: .inMemory())
        let gate = PersistenceOperationGate(expected: 2)
        let first = PairedMac(id: firstMac, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        let second = PairedMac(id: secondMac, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)

        async let firstWrite: Void = gate.arriveAndWait { try await firstClient.upsertPairedMac(first) }
        async let secondWrite: Void = gate.arriveAndWait { try await secondClient.upsertPairedMac(second) }
        _ = try await (firstWrite, secondWrite)

        #expect(Set(try await firstClient.loadPairedMacs().map(\.id)) == [firstMac, secondMac])
    }

    @Test func concurrentAtomicRemoveAndUpsertCannotResurrectOrClobberMacs() async throws {
        let suite = "RemotePersistenceRemoveTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RemoteFilePersistenceStore(defaultsSuiteName: suite, rootURL: root)
        let client = RemotePersistenceClient.fileBacked(store: store, keychain: .inMemory())
        try await client.upsertPairedMac(.init(
            id: firstMac,
            displayName: "Studio",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        ))
        let gate = PersistenceOperationGate(expected: 2)
        let second = PairedMac(id: secondMac, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)

        async let removal: Void = gate.arriveAndWait { try await client.removePairedMac(firstMac) }
        async let upsert: Void = gate.arriveAndWait { try await client.upsertPairedMac(second) }
        _ = try await (removal, upsert)

        #expect(try await client.loadPairedMacs().map(\.id) == [secondMac])
    }

    @Test func partialForgetKeepsRecoverablePreferencesAndRetryIsIdempotent() async throws {
        let suite = "RemotePersistenceClientTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let keychain = RemoteKeychainClient.inMemory()
        try await keychain.saveCredential(firstMac, Data(repeating: 1, count: 32))
        let failingStore = RemoteFilePersistenceStore(
            defaultsSuiteName: suite,
            rootURL: root,
            removeDirectory: { _ in throw TestStorageError.cannotRemoveCache }
        )
        let failing = RemotePersistenceClient.fileBacked(store: failingStore, keychain: keychain)
        let first = PairedMac(id: firstMac, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        let second = PairedMac(id: secondMac, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        try await failing.savePairedMacs([first, second])
        try await failing.saveSelectedMacID(firstMac)
        try await failing.saveLayout(.init(macID: firstMac, selectedControlIDs: [.darkMode], order: [.darkMode]))

        await #expect(throws: TestStorageError.cannotRemoveCache) {
            try await failing.forgetMac(firstMac)
        }
        #expect(try await failing.loadPairedMacs().map(\.id) == [firstMac, secondMac])
        #expect(try await failing.loadSelectedMacID() == firstMac)
        #expect(try await keychain.loadCredential(firstMac) == nil)

        let retry = RemotePersistenceClient.fileBacked(
            store: RemoteFilePersistenceStore(defaultsSuiteName: suite, rootURL: root),
            keychain: keychain
        )
        try await retry.forgetMac(firstMac)
        try await retry.forgetMac(firstMac)
        #expect(try await retry.loadPairedMacs().map(\.id) == [secondMac])
        #expect(try await retry.loadSelectedMacID() == nil)
    }

    @Test func olderAppStateCannotOverwriteNewerClearedStateWhenDeliveredLast() async throws {
        let client = RemotePersistenceClient.inMemory()
        let writerID = UUID()
        let older = RemoteAppPersistenceIntent(
            writerID: writerID,
            sequence: 1,
            selectedMacID: firstMac,
            hasCompletedInitialSetup: true
        )
        let newer = RemoteAppPersistenceIntent(
            writerID: writerID,
            sequence: 2,
            selectedMacID: nil,
            hasCompletedInitialSetup: false
        )

        try await client.saveAppState(newer)
        try await client.saveAppState(older)

        #expect(try await client.loadSelectedMacID() == nil)
        #expect(try await client.loadInitialSetupCompleted() == false)
    }

    @Test func olderClearedStateCannotOverwriteNewerSelectedStateWhenDeliveredLast() async throws {
        let client = RemotePersistenceClient.inMemory()
        let writerID = UUID()
        let older = RemoteAppPersistenceIntent(
            writerID: writerID,
            sequence: 41,
            selectedMacID: nil,
            hasCompletedInitialSetup: false
        )
        let newer = RemoteAppPersistenceIntent(
            writerID: writerID,
            sequence: 42,
            selectedMacID: secondMac,
            hasCompletedInitialSetup: true
        )

        try await client.saveAppState(newer)
        try await client.saveAppState(older)

        #expect(try await client.loadSelectedMacID() == secondMac)
        #expect(try await client.loadInitialSetupCompleted())
    }

    @Test func sameSequenceRetryAfterInjectedFailureIsIdempotent() async throws {
        let failure = AtomicSaveFailure()
        let client = RemotePersistenceClient.inMemory { _ in
            try failure.failFirstAttempt()
        }
        let intent = RemoteAppPersistenceIntent(
            writerID: UUID(),
            sequence: 9,
            selectedMacID: firstMac,
            hasCompletedInitialSetup: true
        )

        await #expect(throws: AtomicSaveTestError.failed) {
            try await client.saveAppState(intent)
        }
        try await client.saveAppState(intent)
        try await client.saveAppState(intent)

        #expect(try await client.loadSelectedMacID() == firstMac)
        #expect(try await client.loadInitialSetupCompleted())
    }

    @Test func sharedFileStoreOrdersAtomicAppStateAcrossClients() async throws {
        let suite = "AtomicAppState-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = RemoteFilePersistenceStore(defaultsSuiteName: suite, rootURL: root)
        let firstClient = RemotePersistenceClient.fileBacked(store: store, keychain: .inMemory())
        let secondClient = RemotePersistenceClient.fileBacked(store: store, keychain: .inMemory())
        let writerID = UUID()
        let older = RemoteAppPersistenceIntent(
            writerID: writerID,
            sequence: 3,
            selectedMacID: firstMac,
            hasCompletedInitialSetup: true
        )
        let newer = RemoteAppPersistenceIntent(
            writerID: writerID,
            sequence: 4,
            selectedMacID: nil,
            hasCompletedInitialSetup: false
        )

        try await secondClient.saveAppState(newer)
        try await firstClient.saveAppState(older)

        #expect(try await firstClient.loadSelectedMacID() == nil)
        #expect(try await secondClient.loadInitialSetupCompleted() == false)
    }

    @Test func reviewDemoPersistenceStartsPopulatedAndKeepsChangesOnlyInItsRuntime() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let persistence = RemotePersistenceClient.reviewDemo(runtime: runtime)

        #expect(try await persistence.loadInitialSetupCompleted())
        let pairedMacs = try await persistence.loadPairedMacs()
        #expect(pairedMacs.map(\.id) == [
            RemoteReviewDemoRuntime.studioMacID,
            RemoteReviewDemoRuntime.travelMacID,
        ])
        #expect(try await persistence.loadSelectedMacID() == RemoteReviewDemoRuntime.studioMacID)

        let layout = try #require(try await persistence.loadLayout(RemoteReviewDemoRuntime.studioMacID))
        let catalog = try #require(try await persistence.loadCatalog(RemoteReviewDemoRuntime.studioMacID))
        let statuses = try #require(try await persistence.loadStatuses(RemoteReviewDemoRuntime.studioMacID))
        #expect(layout.macID == RemoteReviewDemoRuntime.studioMacID)
        #expect(layout.selectedControlIDs.contains(.darkMode))
        #expect(Set(catalog.controls.map(\.id.kind)) == [.builtIn, .shortcut, .evolution])
        #expect(statuses.contains(where: { $0.id == .darkMode }))

        let updatedDarkMode = RemoteControlStatus(
            id: .darkMode,
            isAvailable: true,
            unavailableReason: nil,
            isOn: true,
            secondaryInformation: "On",
            isProcessing: false,
            revision: 999,
            updatedAt: Date(timeIntervalSince1970: 999)
        )
        try await persistence.mergeStatus(RemoteReviewDemoRuntime.studioMacID, updatedDarkMode)
        #expect(try await persistence.loadStatuses(RemoteReviewDemoRuntime.studioMacID)?
            .first(where: { $0.id == .darkMode }) == updatedDarkMode)

        await runtime.reset()
        #expect(try await persistence.loadStatuses(RemoteReviewDemoRuntime.studioMacID)?
            .first(where: { $0.id == .darkMode }) != updatedDarkMode)
    }

    private func status(id: RemoteControlID, isOn: Bool, revision: UInt64) -> RemoteControlStatus {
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

    private func mac(id: UUID, name: String) -> PairedMac {
        PairedMac(
            id: id,
            displayName: name,
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )
    }
}

private enum TestStorageError: Swift.Error, Equatable { case cannotRemoveCache }

private struct AtomicEnvelopeHarness {
    let defaultsSuiteName: String
    let rootURL: URL
    let replacementFailure: AtomicReplacementFailure
    let store: RemoteFilePersistenceStore

    var defaults: UserDefaults { UserDefaults(suiteName: defaultsSuiteName)! }
    var envelopeURL: URL { rootURL.appendingPathComponent("state-envelope-v1.json") }

    static func make() throws -> Self {
        let suite = "AtomicEnvelopeHarness-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let failure = AtomicReplacementFailure()
        let store = RemoteFilePersistenceStore(
            defaults: defaults,
            rootURL: rootURL,
            replaceEnvelope: { temporaryURL, envelopeURL in
                try failure.check()
                guard rename(temporaryURL.path, envelopeURL.path) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
        )
        return Self(defaultsSuiteName: suite, rootURL: rootURL, replacementFailure: failure, store: store)
    }

    func failNextReplacement() { replacementFailure.failNext() }
}

private enum AtomicReplacementTestError: Swift.Error { case failed }

private enum DirectorySynchronizationTestError: Swift.Error { case failed }

private final class DirectorySynchronizationRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private let failingURL: URL?
    private var didFail = false
    private var recordedURLs: [URL] = []

    init(failFirstParentOf rootURL: URL? = nil, failFirstRoot: URL? = nil) {
        self.failingURL = rootURL?.deletingLastPathComponent() ?? failFirstRoot
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return recordedURLs
    }

    func synchronize(_ url: URL) throws {
        lock.lock()
        defer { lock.unlock() }
        recordedURLs.append(url)
        if didFail == false, url == failingURL {
            didFail = true
            throw DirectorySynchronizationTestError.failed
        }
    }
}

private final class AtomicReplacementFailure: @unchecked Sendable {
    private let lock = NSLock()
    private var shouldFail = false

    func failNext() {
        lock.lock()
        shouldFail = true
        lock.unlock()
    }

    func check() throws {
        lock.lock()
        defer { lock.unlock() }
        guard shouldFail else { return }
        shouldFail = false
        throw AtomicReplacementTestError.failed
    }
}

private enum AtomicSaveTestError: Swift.Error, Equatable { case failed }

private final class AtomicSaveFailure: @unchecked Sendable {
    private let lock = NSLock()
    private var shouldFail = true

    func failFirstAttempt() throws {
        lock.lock()
        defer { lock.unlock() }
        guard shouldFail else { return }
        shouldFail = false
        throw AtomicSaveTestError.failed
    }
}

private actor PersistenceOperationGate {
    private let expected: Int
    private var arrivals = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(expected: Int) { self.expected = expected }

    func arriveAndWait(_ operation: @Sendable () async throws -> Void) async throws {
        arrivals += 1
        if arrivals == expected {
            let current = waiters
            waiters.removeAll()
            for waiter in current { waiter.resume() }
        } else {
            await withCheckedContinuation { waiters.append($0) }
        }
        try await operation()
    }
}

private actor KeychainOperationRecorder {
    private(set) var stored: Data?
    private(set) var addCount = 0
    private(set) var deleteCount = 0
    let updateStatus: OSStatus
    let addStatus: OSStatus

    init(stored: Data?, updateStatus: OSStatus, addStatus: OSStatus = errSecSuccess) {
        self.stored = stored
        self.updateStatus = updateStatus
        self.addStatus = addStatus
    }

    nonisolated var operations: RemoteKeychainOperations {
        RemoteKeychainOperations(
            update: { [weak self] _, data in await self?.update(data) ?? errSecNotAvailable },
            add: { [weak self] _, data in await self?.add(data) ?? errSecNotAvailable },
            load: { [weak self] _ in
                guard let self else { return (errSecNotAvailable, nil) }
                let value = await self.stored
                return value.map { (errSecSuccess, $0) } ?? (errSecItemNotFound, nil)
            },
            delete: { [weak self] _ in await self?.delete() ?? errSecNotAvailable },
            deleteIfMatches: { [weak self] _, expected in
                guard let self else { return (errSecNotAvailable, false) }
                return await self.delete(matching: expected)
            }
        )
    }

    private func update(_ data: Data) -> OSStatus {
        if updateStatus == errSecSuccess { stored = data }
        return updateStatus
    }

    private func add(_ data: Data) -> OSStatus {
        addCount += 1
        if addStatus == errSecSuccess { stored = data }
        return addStatus
    }

    private func delete() -> OSStatus {
        deleteCount += 1
        stored = nil
        return errSecSuccess
    }

    private func delete(matching expected: Data) -> (OSStatus, Bool) {
        guard stored == expected else { return (errSecSuccess, false) }
        stored = nil
        deleteCount += 1
        return (errSecSuccess, true)
    }
}

private actor PromotionRaceOperations {
    private let transactionID: UUID
    private var values: [UUID: Data]
    private var shouldRaceDelete = true

    init(transactionID: UUID, credential: Data) {
        self.transactionID = transactionID
        values = [transactionID: credential]
    }

    nonisolated var operations: RemoteKeychainOperations {
        RemoteKeychainOperations(
            update: { [weak self] id, data in
                guard let self else { return errSecNotAvailable }
                return await self.update(id, data)
            },
            add: { [weak self] id, data in
                guard let self else { return errSecNotAvailable }
                return await self.add(id, data)
            },
            load: { [weak self] id in
                guard let self else { return (errSecNotAvailable, nil) }
                return await self.load(id)
            },
            delete: { [weak self] id in
                guard let self else { return errSecNotAvailable }
                return await self.delete(id)
            },
            deleteIfMatches: { [weak self] id, expected in
                guard let self else { return (errSecNotAvailable, false) }
                return await self.delete(id, matching: expected)
            }
        )
    }

    func removeRacedProvisional() { values[transactionID] = nil }

    private func update(_ id: UUID, _ data: Data) -> OSStatus {
        guard values[id] != nil else { return errSecItemNotFound }
        values[id] = data
        return errSecSuccess
    }

    private func add(_ id: UUID, _ data: Data) -> OSStatus {
        guard values[id] == nil else { return errSecDuplicateItem }
        values[id] = data
        return errSecSuccess
    }

    private func load(_ id: UUID) -> (OSStatus, Data?) {
        values[id].map { (errSecSuccess, $0) } ?? (errSecItemNotFound, nil)
    }

    private func delete(_ id: UUID) -> OSStatus {
        values[id] = nil
        return errSecSuccess
    }

    private func delete(_ id: UUID, matching expected: Data) -> (OSStatus, Bool) {
        guard values[id] == expected else { return (errSecSuccess, false) }
        if id == transactionID, shouldRaceDelete {
            shouldRaceDelete = false
            values[id] = Data(repeating: 99, count: 32)
            return (errSecSuccess, false)
        }
        values[id] = nil
        return (errSecSuccess, true)
    }
}
