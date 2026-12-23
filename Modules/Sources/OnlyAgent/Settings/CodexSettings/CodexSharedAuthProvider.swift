import CodexKit

/// Every runtime keeps its own copy of the one keychain session, and a refresh replaces the refresh token.
/// A runtime with an outdated copy therefore adopts the stored session instead of spending a used token.
actor CodexSharedAuthProvider: ChatGPTAuthProviding {
    private let base: any ChatGPTAuthProviding
    private let store: any SessionSecureStoring
    private var refreshing: Task<ChatGPTSession, any Error>?

    init(base: any ChatGPTAuthProviding, store: any SessionSecureStoring) {
        self.base = base
        self.store = store
    }

    func signInInteractively() async throws -> ChatGPTSession { try await base.signInInteractively() }

    func signOut(session: ChatGPTSession?) async { await base.signOut(session: session) }

    func refresh(session: ChatGPTSession, reason: ChatGPTAuthRefreshReason) async throws -> ChatGPTSession {
        if let refreshing { return try await refreshing.value }
        let stored = try store.loadSession() ?? session
        if stored.accessToken != session.accessToken, !stored.requiresRefresh() { return stored }
        let task = Task { [base, store] in
            let refreshed = try await base.refresh(session: stored, reason: reason)
            try store.saveSession(refreshed)
            return refreshed
        }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }
}
