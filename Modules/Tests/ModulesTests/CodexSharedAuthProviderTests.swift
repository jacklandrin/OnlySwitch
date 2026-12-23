import CodexKit
import ConcurrencyExtras
import Foundation
import Testing
@testable import OnlyAgent

struct CodexSharedAuthProviderTests {
    private struct Store: SessionSecureStoring {
        let session: LockIsolated<ChatGPTSession?>
        func loadSession() -> ChatGPTSession? { session.value }
        func saveSession(_ session: ChatGPTSession) { self.session.setValue(session) }
        func deleteSession() { session.setValue(nil) }
    }

    private struct Base: ChatGPTAuthProviding {
        let spent = LockIsolated<[String]>([])
        func signInInteractively() async throws -> ChatGPTSession { throw CancellationError() }
        func signOut(session: ChatGPTSession?) async {}
        func refresh(session: ChatGPTSession, reason: ChatGPTAuthRefreshReason) async throws -> ChatGPTSession {
            spent.withValue { $0.append(session.refreshToken ?? "") }
            await Task.yield()
            return CodexSharedAuthProviderTests.session("new", expiresIn: 3600)
        }
    }

    private static func session(_ name: String, expiresIn seconds: TimeInterval) -> ChatGPTSession {
        ChatGPTSession(
            accessToken: name, refreshToken: "refresh-\(name)", account: .init(id: "1", email: "", plan: .plus),
            expiresAt: Date().addingTimeInterval(seconds)
        )
    }

    private let old = session("old", expiresIn: 0)

    @Test func eachRefreshTokenIsSpentOnce() async throws {
        let store = Store(session: LockIsolated(old))
        let base = Base()
        let provider = CodexSharedAuthProvider(base: base, store: store)
        async let first = provider.refresh(session: old, reason: .unauthorized)
        async let second = provider.refresh(session: old, reason: .unauthorized)
        #expect(try await [first, second].map(\.accessToken) == ["new", "new"])
        #expect(try await provider.refresh(session: old, reason: .unauthorized).accessToken == "new")
        #expect(base.spent.value == ["refresh-old"])
        #expect(store.session.value?.accessToken == "new")
    }

    @Test func aRejectedCurrentSessionIsStillRefreshed() async throws {
        let current = Self.session("current", expiresIn: 3600)
        let base = Base()
        let provider = CodexSharedAuthProvider(base: base, store: Store(session: LockIsolated(current)))
        _ = try await provider.refresh(session: current, reason: .unauthorized)
        #expect(base.spent.value == ["refresh-current"])
    }
}
