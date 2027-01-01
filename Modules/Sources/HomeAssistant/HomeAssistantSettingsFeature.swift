import ComposableArchitecture
import Foundation

/// The settings page: address, token and removal.
///
/// Connecting runs in this order, and a failure ends it: verify, store the token, store the origin. So the
/// stored origin never points to a server without a token, and until the new token is stored nothing of the
/// old server has changed. Storing the origin follows the token in the same effect, without a suspension
/// between them that could be cancelled. Removing deletes the token first and then the origin.
@Reducer
public struct HomeAssistantSettingsFeature {
    public enum Failure: Equatable, Sendable {
        case address(HomeAssistantAddressError)
        case verification(HomeAssistantVerificationError)
        /// The token could not be stored. The server before is unchanged.
        case tokenNotSaved
        /// The token could not be deleted. The server is kept.
        case tokenNotRemoved
    }

    public enum Confirmation: Equatable, Sendable {
        /// `http` to a host that is not local. Accepting connects to exactly this server.
        case unencrypted(HomeAssistantServer)
        case removal
    }

    @ObservableState
    public struct State: Equatable {
        /// The stored server.
        public internal(set) var server: HomeAssistantServer?
        /// The draft of the address, at first the stored origin.
        public internal(set) var address: String
        /// The draft of the token. Never filled from the Keychain, and empty after saving.
        public internal(set) var token = ""
        /// The Keychain has a token for the origin of `server`.
        public internal(set) var hasSavedToken = false
        /// From Connect until the server is stored or an error is shown.
        public internal(set) var isVerifying = false
        public internal(set) var isRemoving = false
        public internal(set) var confirmation: Confirmation?
        /// Cleared by editing and by the next attempt.
        public internal(set) var failure: Failure?

        public init(server: HomeAssistantServer? = nil) {
            self.server = server
            address = server?.origin ?? ""
        }

        /// Shows "Saved in Keychain". False as soon as the address has another origin than `server`,
        /// which also means that a token has to be entered.
        public var isTokenSaved: Bool {
            guard hasSavedToken, let server else { return false }
            return (try? HomeAssistantServer.parse(address))?.origin == server.origin
        }

        /// Both fields have text and nothing is running.
        public var canConnect: Bool {
            !isBusy && !Self.isBlank(address) && !Self.isBlank(token)
        }

        var isBusy: Bool { isVerifying || isRemoving }

        private static func isBlank(_ text: String) -> Bool {
            text.allSatisfy(\.isWhitespace)
        }
    }

    /// While `isVerifying` or `isRemoving`, edits and buttons are ignored.
    public enum Action: Equatable, Sendable {
        /// The page is visible: looks whether the Keychain has a token.
        case appeared
        /// Carries the answer only, never the token.
        case savedTokenChecked(origin: String, Bool)
        /// Also closes a confirmation, which belongs to the address before.
        case addressChanged(String)
        case tokenChanged(String)
        case connectTapped
        case connectFinished(HomeAssistantServer, Failure?)
        case removeTapped
        case removeFinished(Failure?)
        case confirmationAccepted
        case confirmationDismissed
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Equatable, Sendable {
            /// A server was stored, maybe the same one with a new token, or removed.
            case serverChanged(HomeAssistantServer?)
        }
    }

    @Dependency(\.homeAssistantClient) var client
    @Dependency(\.homeAssistantCredentialClient) var credentials
    @Dependency(\.homeAssistantSettingsClient) var settings

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .appeared:
                guard let origin = state.server?.origin else { return .none }
                return .run { [credentials] send in
                    let isSaved = (try? await credentials.token(origin)) != nil
                    await send(.savedTokenChecked(origin: origin, isSaved))
                }

            case let .savedTokenChecked(origin, isSaved):
                if origin == state.server?.origin { state.hasSavedToken = isSaved }
                return .none

            case let .addressChanged(address):
                guard !state.isBusy else { return .none }
                state.address = address
                state.confirmation = nil
                state.failure = nil
                return .none

            case let .tokenChanged(token):
                guard !state.isBusy else { return .none }
                state.token = token
                state.failure = nil
                return .none

            case .connectTapped:
                guard state.canConnect else { return .none }
                state.failure = nil
                state.confirmation = nil
                let server: HomeAssistantServer
                do throws(HomeAssistantAddressError) {
                    server = try HomeAssistantServer.parse(state.address)
                } catch {
                    state.failure = .address(error)
                    return .none
                }
                guard server.isEncrypted || server.isLocal else {
                    state.confirmation = .unencrypted(server)
                    return .none
                }
                return connect(to: server, &state)

            case let .connectFinished(server, failure):
                state.isVerifying = false
                if let failure {
                    state.failure = failure
                    return .none
                }
                state.server = server
                state.address = server.origin
                state.token = ""
                state.hasSavedToken = true
                return .send(.delegate(.serverChanged(server)))

            case .removeTapped:
                guard !state.isBusy, state.server != nil else { return .none }
                state.confirmation = .removal
                return .none

            case .confirmationAccepted:
                let confirmation = state.confirmation
                state.confirmation = nil
                switch confirmation {
                case let .unencrypted(server):
                    return state.canConnect ? connect(to: server, &state) : .none
                case .removal:
                    return remove(&state)
                case nil:
                    return .none
                }

            case .confirmationDismissed:
                state.confirmation = nil
                return .none

            case let .removeFinished(failure):
                state.isRemoving = false
                if let failure {
                    state.failure = failure
                    return .none
                }
                state = State()
                return .send(.delegate(.serverChanged(nil)))

            case .delegate:
                return .none
            }
        }
    }

    /// Verifies, stores the token and then the origin.
    private func connect(to server: HomeAssistantServer, _ state: inout State) -> EffectOf<Self> {
        state.isVerifying = true
        let token = state.token.trimmingCharacters(in: .whitespacesAndNewlines)
        return .run { [client, credentials, settings] send in
            do {
                try await client.verify(server, token)
            } catch {
                let reason = error as? HomeAssistantVerificationError ?? .failed(.unreachable)
                await send(.connectFinished(server, .verification(reason)))
                return
            }
            do {
                try await credentials.save(token, server.origin)
            } catch {
                await send(.connectFinished(server, .tokenNotSaved))
                return
            }
            // No suspension since the token was stored.
            settings.setServerOrigin(server.origin)
            await send(.connectFinished(server, nil))
        }
    }

    /// Deletes the token first, then the origin.
    private func remove(_ state: inout State) -> EffectOf<Self> {
        state.isRemoving = true
        state.failure = nil
        return .run { [credentials, settings] send in
            do {
                try await credentials.deleteAll()
            } catch {
                await send(.removeFinished(.tokenNotRemoved))
                return
            }
            settings.setServerOrigin(nil)
            await send(.removeFinished(nil))
        }
    }
}
