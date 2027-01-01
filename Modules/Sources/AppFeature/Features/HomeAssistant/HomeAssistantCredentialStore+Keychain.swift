import Foundation
import HomeAssistant
import Security

extension HomeAssistantCredentialBackend {
    static let keychainService = "jacklandrin.OnlySwitch.home-assistant"

    /// The generic password items of one service, with the queries of the remote credentials.
    static let keychain = Self(
        accounts: {
            var query = RemoteCredentialStore.baseQuery(service: keychainService)
            query[kSecMatchLimit] = kSecMatchLimitAll
            query[kSecReturnAttributes] = true
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound { return [] }
            guard status == errSecSuccess else { throw RemoteCredentialStore.Error.keychain(status) }
            let items = (result as? [[CFString: Any]]) ?? (result as? [CFString: Any]).map { [$0] } ?? []
            return items.compactMap { $0[kSecAttrAccount] as? String }
        },
        load: { try RemoteCredentialStore.loadData(service: keychainService, account: $0) },
        upsert: { try RemoteCredentialStore.upsert(data: $0, service: keychainService, account: $1) },
        delete: { account in
            let query = RemoteCredentialStore.baseQuery(service: keychainService, account: account)
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw RemoteCredentialStore.Error.keychain(status)
            }
        }
    )
}

extension HomeAssistantCredentialClient {
    static let app = HomeAssistantCredentialStore(backend: .keychain).client
}
