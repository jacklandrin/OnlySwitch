import Foundation
import Network
import RemoteCore

extension RemoteConnectionRuntime {
    func connectWithRetry(_ mac: PairedMac, generation expectedGeneration: UInt64) async {
        // Let Bonjour report local routes before trying the saved fallback on a cold start.
        let initial = Self.discoveryGrace(for: mac, hasLocalRoute: discovered[mac.id]?.isEmpty == false)
        let delays: [Duration] = [initial, .milliseconds(500), .seconds(1), .seconds(2), .seconds(4), .seconds(8)]
        for delay in delays {
            guard Task.isCancelled == false, foregrounded, generation == expectedGeneration, selected?.id == mac.id else { return }
            do {
                if delay != .zero { try await Task.sleep(for: delay) }
                if try await recoverPreparedPairingIfNeeded(mac, expectedGeneration: expectedGeneration) { return }
                let candidates = Self.routes(for: mac, discovered: Array((discovered[mac.id] ?? [:]).values))
                guard candidates.isEmpty == false else {
                    throw RemoteProtocolError(code: .requestTimedOut, message: "Mac was not found on the local network")
                }
                guard let credential = try await keychain.loadCredential(mac.id), credential.count == 32 else {
                    await markRequiresPairing(mac.id)
                    eventHub.yield(.offline(mac.id, "Pairing is required"))
                    return
                }
                eventHub.yield(.connecting(mac.id))
                let newSessionToken = UUID()
                let connected: RemoteClientSession
                let endpoint: NWEndpoint
                do {
                    (endpoint, connected) = try await authenticate(
                        mac.id, routes: candidates.map(\.endpoint), credential: credential,
                        sessionToken: newSessionToken, expectedGeneration: expectedGeneration
                    )
                } catch is RemoteClientSession.AuthenticatedCredentialRevocation {
                    guard generation == expectedGeneration,
                          selected?.id == mac.id,
                          foregrounded else { return }
                    let revocation = beginRevocation(
                        macID: mac.id,
                        credential: credential,
                        generation: expectedGeneration,
                        authenticatedSessionToken: newSessionToken,
                        source: .offline
                    )
                    await commitRevocation(revocation)
                    return
                }
                guard generation == expectedGeneration, selected?.id == mac.id, foregrounded, !Task.isCancelled else {
                    await connected.close()
                    return
                }
                session = connected
                sessionToken = newSessionToken
                selected?.lastEndpointDescription = String(describing: endpoint)
                selected?.lastConnectedAt = .now
                try? await persistence.updateEndpoint(
                    mac.id,
                    selected?.lastEndpointDescription,
                    selected?.lastConnectedAt
                )
                guard generation == expectedGeneration, sessionToken == newSessionToken, foregrounded else { return }
                eventHub.yield(.sessionStarted(mac.id, newSessionToken))
                eventHub.yield(.authenticated(mac.id))
                connected.startReceiving()
                try? await connected.requestAphroditeLibraryIfSupported()
                do {
                    try await catalogRequest(connected)
                } catch {
                    await connected.close()
                    if Self.shouldClearSession(currentToken: sessionToken, failedToken: newSessionToken) {
                        session = nil
                        sessionToken = nil
                    }
                    throw error
                }
                return
            } catch is CancellationError {
                return
            } catch {
                guard generation == expectedGeneration, selected?.id == mac.id, foregrounded else { return }
                eventHub.yield(.offline(mac.id, Self.safeMessage(error)))
            }
        }
    }

    private func authenticate(
        _ id: UUID,
        routes: [NWEndpoint],
        credential: Data,
        sessionToken token: UUID,
        expectedGeneration: UInt64
    ) async throws -> (NWEndpoint, RemoteClientSession) {
        try await Self.firstReachable(routes) { [weak self, deviceID] endpoint in
            guard await self?.canReconnect(id, generation: expectedGeneration) == true else { throw CancellationError() }
            return try await RemoteClientSession.authenticate(
                endpoint: endpoint, expectedMacID: id, credential: credential,
                deviceID: deviceID, deviceName: RemoteDeviceIdentity.name, sessionToken: token,
                event: { [weak self] message in
                    await self?.handle(message, macID: id, sessionToken: token)
                },
                disconnected: { [weak self] error in
                    await self?.sessionDisconnected(macID: id, sessionToken: token, error: error)
                }
            )
        }
    }

    private func canReconnect(_ id: UUID, generation expectedGeneration: UInt64) -> Bool {
        generation == expectedGeneration && selected?.id == id && foregrounded && !Task.isCancelled
    }

    private func recoverPreparedPairingIfNeeded(
        _ mac: PairedMac,
        expectedGeneration: UInt64
    ) async throws -> Bool {
        guard let record = try await persistence.loadPreparedPairingState(),
              record.candidate.id == mac.id else { return false }

        let provisional = try await keychain.loadProvisionalCredential(record.transactionID)
        let committed = try await keychain.loadCredential(mac.id)
        let credential = [provisional, committed]
            .compactMap { $0 }
            .first { RemoteKeychainClient.credentialVerifier($0) == record.candidateCredentialVerifier }

        guard let credential else {
            guard record.phase == .prepared else {
                throw RemoteProtocolError(code: .authenticationFailed, message: "Pairing recovery credential is unavailable")
            }
            try await restorePersistedPreparedPairing(record)
            installPreviousSelection(from: record, expectedGeneration: expectedGeneration)
            return true
        }

        let candidates = Self.routes(for: record.candidate, discovered: Array((discovered[mac.id] ?? [:]).values))
        let recoveryToken = UUID()
        let endpoint: NWEndpoint
        let recovered: RemoteClientSession
        do {
            (endpoint, recovered) = try await authenticate(
                mac.id, routes: candidates.map(\.endpoint), credential: credential,
                sessionToken: recoveryToken, expectedGeneration: expectedGeneration
            )
        } catch {
            guard record.phase == .prepared, canReconnect(mac.id, generation: expectedGeneration) else { throw error }
            try await restorePersistedPreparedPairing(record)
            installPreviousSelection(from: record, expectedGeneration: expectedGeneration)
            return true
        }
        guard canReconnect(mac.id, generation: expectedGeneration) else {
            await closeSession(recovered)
            throw CancellationError()
        }
        if record.phase == .prepared {
            await recovered.abortPairing(record.transactionID)
            await closeSession(recovered)
            try await restorePersistedPreparedPairing(record)
            installPreviousSelection(from: record, expectedGeneration: expectedGeneration)
            return true
        }

        finalizingTransactionID = record.transactionID
        defer { finalizingTransactionID = nil }
        do {
            let state = try await Self.withTimeout(.seconds(10)) {
                try await recovered.resolvePairing(record.transactionID)
            }
            guard state == .committed else {
                throw RemoteProtocolError(code: .authenticationFailed, message: "Pairing recovery was not committed")
            }
            let catalog = try await Self.withTimeout(.seconds(10)) { try await recovered.receiveCatalog() }
            try Self.validateCatalog(catalog, minimumRevision: 0)
            try await localStateMutations.run { [keychain, persistence] in
                guard try await keychain.promoteProvisionalCredential(
                    record.transactionID,
                    mac.id,
                    record.candidateCredentialVerifier
                ) else {
                    throw RemoteProtocolError(code: .authenticationFailed, message: "Pairing credential ownership changed")
                }
                try await persistence.finalizePairingState(record.transactionID)
            }
            guard generation == expectedGeneration,
                  selected?.id == mac.id,
                  foregrounded else {
                throw CancellationError()
            }
            session = recovered
            sessionToken = recoveryToken
            selected = record.candidate
            selected?.lastEndpointDescription = String(describing: endpoint)
            selected?.lastConnectedAt = .now
            eventHub.yield(.sessionStarted(mac.id, recoveryToken))
            eventHub.yield(.authenticated(mac.id))
            eventHub.yield(.catalog(mac.id, catalog.revision, catalog.controls))
            try? await persistence.saveCatalog(mac.id, catalog.revision, catalog.controls)
            recovered.startReceiving()
            try? await recovered.requestAphroditeLibraryIfSupported()
            return true
        } catch {
            await closeSession(recovered)
            throw error
        }
    }

    private func restorePersistedPreparedPairing(_ record: PreparedPairingPersistenceRecord) async throws {
        try await localStateMutations.run { [keychain, persistence] in
            guard try await keychain.deleteProvisionalCredential(
                record.transactionID,
                record.candidateCredentialVerifier
            ) else {
                throw RemoteProtocolError(code: .authenticationFailed, message: "Pairing credential ownership changed")
            }
            try await persistence.restorePairingState(record)
        }
    }

    private func installPreviousSelection(
        from record: PreparedPairingPersistenceRecord,
        expectedGeneration: UInt64
    ) {
        if generation == expectedGeneration {
            selected = record.previous.pairedMacs.first { $0.id == record.previous.selectedMacID }
        }
        eventHub.yield(.persistenceRestored)
    }

    private func replaceSession(_ newSession: RemoteClientSession, token: UUID, selectedMac: PairedMac) async {
        connectionTask?.cancel()
        connectionTask = nil
        if let session { await session.close() }
        session = newSession
        sessionToken = token
        selected = selectedMac
    }
}
