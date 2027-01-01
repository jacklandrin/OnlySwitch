import Foundation
import RemoteCore

extension RemotePeerSession {
    func requireHomeAssistant() throws {
        guard negotiatedVersion?.supportsHomeAssistantRemote == true else {
            throw RemoteProtocolError(code: .actionNotSupported, message: "Home Assistant requires a newer OnlySwitch")
        }
    }

    func updateHomeAssistantSubscription(_ subscription: RemoteHomeAssistantSubscription) async {
        isHomeAssistantSubscribed = false
        // Waits: the old reader could otherwise take the first snapshot of the new scope. It never waits for the
        // connection, so a phone that does not read holds up no message.
        let reader = homeAssistantTask
        homeAssistantTask = nil
        reader?.cancel()
        await reader?.value
        guard case .authenticated = state else { return }
        guard !subscription.scope.isEmpty else { return await homeAssistant.unsubscribe(id) }
        await homeAssistant.subscribe(id, subscription)
        // The session can have ended meanwhile.
        guard case .authenticated = state else { return await homeAssistant.unsubscribe(id) }
        isHomeAssistantSubscribed = true
        readHomeAssistant()
    }

    /// Takes one snapshot, unless the connection still has the one before. Then the end of that send calls this again.
    private func readHomeAssistant() {
        guard isHomeAssistantSubscribed, homeAssistantSend == nil, case .authenticated = state else { return }
        let nextSnapshot = homeAssistant.nextSnapshot
        let peerID = id
        homeAssistantTask = Task { [weak self] in
            guard let snapshot = await nextSnapshot(peerID) else { return }
            await self?.sendHomeAssistant(snapshot)
        }
    }

    /// The send is a task of its own, which a new scope does not cancel: a cancelled send returns at once although its
    /// frame stays in the connection, so that every new scope would add another one.
    private func sendHomeAssistant(_ snapshot: RemoteHomeAssistantSnapshot) {
        guard !Task.isCancelled, case .authenticated = state else { return }
        homeAssistantSend = Task { [weak self] in
            do {
                try await self?.sendEncrypted(.homeAssistantSnapshot(snapshot))
            } catch {
                // Send failures end only this stream; the session loop handles disconnects.
                return
            }
            await self?.finishHomeAssistantSend()
        }
    }

    private func finishHomeAssistantSend() {
        homeAssistantSend = nil
        readHomeAssistant()
    }

    /// Returns as soon as the command is accepted, so that a slow Home Assistant holds up no other message.
    func handleHomeAssistantCommand(_ command: RemoteHomeAssistantCommand) async throws {
        guard homeAssistantCommands.count < RemoteHomeAssistantLimits.pendingCommands else {
            try await sendEncrypted(.homeAssistantCommandResult(
                .init(requestID: command.requestID, failure: .rejected)
            ))
            return
        }
        let reply = await homeAssistant.submit(id, command)
        let key = UUID()
        homeAssistantCommands[key] = Task { [weak self] in
            let result = await reply.value
            await self?.finishHomeAssistantCommand(key, result)
        }
    }

    private func finishHomeAssistantCommand(_ key: UUID, _ result: RemoteHomeAssistantCommandResult) async {
        guard homeAssistantCommands[key] != nil, case .authenticated = state else { return }
        try? await sendEncrypted(.homeAssistantCommandResult(result))
        // Only now: results for a phone that does not read would otherwise pile up without a limit.
        homeAssistantCommands[key] = nil
    }

    /// For a session that ends. Calls to Home Assistant are not taken back; their results are dropped.
    func endHomeAssistant() async {
        homeAssistantCommands = [:]
        isHomeAssistantSubscribed = false
        homeAssistantTask?.cancel()
        homeAssistantTask = nil
        // Not awaited: the connection is only cancelled afterwards.
        homeAssistantSend?.cancel()
        await homeAssistant.unsubscribe(id)
    }
}
