import Extensions
import Foundation
import HomeAssistant
import OSLog

/// Items of one Keychain service, each named by its account.
struct HomeAssistantCredentialBackend: Sendable {
    var accounts: @Sendable () throws -> [String]
    /// `nil` if there is no item.
    var load: @Sendable (_ account: String) throws -> Data?
    /// Adds or replaces one item. A failure leaves the value before it.
    var upsert: @Sendable (_ data: Data, _ account: String) throws -> Void
    /// Deleting a missing item is not an error.
    var delete: @Sendable (_ account: String) throws -> Void
}

/// Keeps the access token under the origin it belongs to. There is normally one item.
actor HomeAssistantCredentialStore {
    private let backend: HomeAssistantCredentialBackend

    init(backend: HomeAssistantCredentialBackend) {
        self.backend = backend
    }

    /// The token of exactly this origin.
    func token(for origin: String) throws -> String? {
        guard !origin.isEmpty, let data = try backend.load(origin) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Writes the new token first and only then deletes those of other origins, so a failed write changes
    /// nothing. Once the token is written the call succeeds: what could not be deleted is logged and
    /// deleted by the next `save` or `deleteAll`. Throwing then would report a saved token as lost.
    func save(_ token: String, for origin: String) throws {
        try backend.upsert(Data(token.utf8), origin)
        do {
            try delete(try backend.accounts().filter { $0 != origin })
        } catch {
            Logger.homeAssistant.warning("An older Home Assistant token could not be deleted")
        }
    }

    /// Tries every item, also after a failure, and throws if one is left.
    func deleteAll() throws {
        try delete(try backend.accounts())
    }

    private func delete(_ accounts: [String]) throws {
        var failure: (any Error)?
        for account in accounts {
            do {
                try backend.delete(account)
            } catch {
                failure = error
            }
        }
        if let failure { throw failure }
    }

    nonisolated var client: HomeAssistantCredentialClient {
        HomeAssistantCredentialClient(
            token: { try await self.token(for: $0) },
            save: { try await self.save($0, for: $1) },
            deleteAll: { try await self.deleteAll() }
        )
    }
}
