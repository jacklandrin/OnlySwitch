import ComposableArchitecture
import Foundation
import RemoteCore

@Reducer
struct MacManagementFeature {
    @ObservableState
    struct State: Equatable {
        var mac: PairedMac
        var host: String
        var port: String
        var isSavingEndpoint = false
        var endpointIssue: EndpointIssue?
        var connectionStatus: MacConnectionStatus
        var isForgetConfirmationPresented = false
        var isForgetting = false
        var issue: Issue?

        init(mac: PairedMac, connectionStatus: MacConnectionStatus = .unknown) {
            self.mac = mac
            host = mac.tailscaleEndpoint?.host ?? ""
            port = String(mac.tailscaleEndpoint?.port ?? RemotePairingInvitation.defaultPort)
            self.connectionStatus = connectionStatus
        }

        var hasEndpointChanges: Bool {
            guard let endpoint = mac.tailscaleEndpoint else { return !host.isEmpty }
            return host != endpoint.host || port != String(endpoint.port)
        }

        func validatedEndpoint() throws -> RemoteDirectEndpoint? {
            let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            guard port.utf8.allSatisfy({ (48...57).contains($0) }), let number = UInt16(port),
                  let endpoint = try? RemoteDirectEndpoint(host: trimmed, port: number), endpoint.isTailscale
            else { throw EndpointIssue.invalid }
            return endpoint
        }
    }

    enum EndpointIssue: Error, Equatable {
        case invalid
        case saveFailed

        var message: LocalizedStringResource {
            switch self {
            case .invalid: "Invalid Tailscale address or port."
            case .saveFailed: "Could not save changes."
            }
        }
    }

    enum Issue: Equatable, Sendable {
        case forgetFailed

        var message: LocalizedStringResource {
            "OnlySwitch couldn’t remove all local data for this Mac. Retry to finish forgetting it."
        }
    }

    enum OperationResult: Equatable, Sendable { case success, failure }

    enum Action: Equatable {
        case hostChanged(String)
        case portChanged(String)
        case saveEndpointTapped
        case endpointSaved(RemoteDirectEndpoint?)
        case endpointSaveFailed
        case forgetTapped
        case forgetConfirmationDismissed
        case confirmForgetTapped
        case retryForgetTapped
        case forgetResponse(OperationResult)
        case rePairTapped
        case delegate(Delegate)
    }

    enum Delegate: Equatable {
        case endpointChanged(UUID, RemoteDirectEndpoint?)
        case forgotten(UUID)
        case rePair(UUID)
    }

    @Dependency(\.remoteConnection) var connection
    @Dependency(\.remotePersistence) var persistence
    private enum CancelID { case forget }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case let .hostChanged(value):
                guard !state.isSavingEndpoint else { return .none }
                state.host = value
                state.endpointIssue = nil
                return .none

            case let .portChanged(value):
                guard !state.isSavingEndpoint else { return .none }
                state.port = value
                state.endpointIssue = nil
                return .none

            case .saveEndpointTapped:
                guard !state.isSavingEndpoint, !state.isForgetting, state.hasEndpointChanges else { return .none }
                let endpoint: RemoteDirectEndpoint?
                do { endpoint = try state.validatedEndpoint() }
                catch {
                    state.endpointIssue = .invalid
                    return .none
                }
                state.isSavingEndpoint = true
                state.endpointIssue = nil
                return .run { [id = state.mac.id, persistence] send in
                    do {
                        try await persistence.updateTailscaleEndpoint(id, endpoint)
                        await send(.endpointSaved(endpoint))
                    } catch {
                        await send(.endpointSaveFailed)
                    }
                }

            case let .endpointSaved(endpoint):
                guard state.isSavingEndpoint else { return .none }
                state.isSavingEndpoint = false
                state.mac.tailscaleEndpoint = endpoint
                state.host = endpoint?.host ?? ""
                state.port = String(endpoint?.port ?? RemotePairingInvitation.defaultPort)
                return .send(.delegate(.endpointChanged(state.mac.id, endpoint)))

            case .endpointSaveFailed:
                state.isSavingEndpoint = false
                state.endpointIssue = .saveFailed
                return .none

            case .forgetTapped:
                guard !state.isForgetting, !state.isSavingEndpoint else { return .none }
                state.isForgetConfirmationPresented = true
                return .none

            case .forgetConfirmationDismissed:
                state.isForgetConfirmationPresented = false
                return .none

            case .confirmForgetTapped, .retryForgetTapped:
                guard !state.isForgetting, !state.isSavingEndpoint else { return .none }
                state.isForgetConfirmationPresented = false
                state.isForgetting = true
                state.issue = nil
                let id = state.mac.id
                return .run { [connection] send in
                    do {
                        try await connection.forgetMac(id)
                        await send(.forgetResponse(.success))
                    } catch is CancellationError {
                        return
                    } catch {
                        await send(.forgetResponse(.failure))
                    }
                }
                .cancellable(id: CancelID.forget, cancelInFlight: true)

            case .forgetResponse(.failure):
                state.isForgetting = false
                state.issue = .forgetFailed
                return .none

            case .forgetResponse(.success):
                state.isForgetting = false
                return .send(.delegate(.forgotten(state.mac.id)))

            case .rePairTapped:
                guard !state.isSavingEndpoint else { return .none }
                return .send(.delegate(.rePair(state.mac.id)))

            case .delegate:
                return .none
            }
        }
    }
}

enum MacConnectionStatus: Equatable, Sendable {
    case unknown
    case connecting
    case connected
    case offline(String?)
    case needsPairing

    var title: LocalizedStringResource {
        switch self {
        case .unknown: "Not connected"
        case .connecting: "Connecting…"
        case .connected: "Connected"
        case .offline: "Offline"
        case .needsPairing: "Pairing required"
        }
    }
}
