import Foundation

extension HomeAssistantConnection {
    /// Uses its own socket and the given token. Each answer has 10 s.
    func verify(_ server: HomeAssistantServer, token: String) async throws(HomeAssistantVerificationError) {
        let socket = environment.makeSocket(server.webSocketURL)
        let failure: HomeAssistantVerificationError?
        do {
            failure = try await authenticate(socket, token: token)
        } catch is HomeAssistantMessageError {
            failure = .failed(.notHomeAssistant)
        } catch {
            failure = .failed(.classify(error))
        }
        await socket.close()
        if let failure { throw failure }
    }

    private func authenticate(
        _ socket: any HomeAssistantSocket,
        token: String
    ) async throws -> HomeAssistantVerificationError? {
        guard try await answer(from: socket) == .authRequired else { return .failed(.notHomeAssistant) }
        try await socket.send(HomeAssistantRequest.auth(token: token))
        switch try await answer(from: socket) {
        case .authOK: return nil
        case .authInvalid: return .tokenRejected
        default: return .failed(.protocolError)
        }
    }

    /// The first message of the next frame, within 10 s.
    private func answer(from socket: any HomeAssistantSocket) async throws -> HomeAssistantMessage? {
        let clock = environment.clock
        return try await withThrowingTaskGroup(of: HomeAssistantMessage?.self) { group in
            group.addTask { try HomeAssistantMessage.parse(await socket.receive()).first }
            group.addTask {
                try await clock.sleep(for: .seconds(10))
                throw HomeAssistantFailure.unreachable
            }
            defer { group.cancelAll() }
            return try await group.next() ?? nil
        }
    }
}
