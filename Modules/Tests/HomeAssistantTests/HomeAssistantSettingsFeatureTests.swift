import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

@MainActor
struct HomeAssistantSettingsFeatureTests {
    private let clock = TestClock()
    private let fake = FakeHomeAssistant()
    private let oldOrigin = "http://old.local"
    private let token = "secret-token"

    /// With `address`, a server is stored and its token is in the Keychain.
    private func makeStore(saved address: String? = nil) throws -> TestStoreOf<HomeAssistantSettingsFeature> {
        var state = HomeAssistantSettingsFeature.State(server: try address.map(server))
        if let origin = state.server?.origin {
            state.hasSavedToken = true
            fake.tokens.setValue([origin: "old-token"])
        }
        let store = TestStore(initialState: state) {
            HomeAssistantSettingsFeature()
        } withDependencies: {
            fake.install(in: &$0, clock: clock)
        }
        store.exhaustivity = .off
        return store
    }

    private func enter(
        _ address: String, token: String? = nil, in store: TestStoreOf<HomeAssistantSettingsFeature>
    ) async {
        await store.send(.addressChanged(address))
        await store.send(.tokenChanged(token ?? self.token))
    }

    private func dump(_ store: TestStoreOf<HomeAssistantSettingsFeature>) -> String {
        String(reflecting: store.state)
    }

    // MARK: - Connecting

    @Test func connectingVerifiesThenStoresTheTokenThenTheAddress() async throws {
        let store = try makeStore()
        await enter(" HA.local:80/lovelace/0 ", token: " \(token)\n", in: store)
        #expect(store.state.canConnect)
        #expect(dump(store).contains(token), "The draft is visible to this check")
        await store.send(.connectTapped)
        #expect(store.state.isVerifying)
        await store.receive(\.connectFinished)
        await store.receive(\.delegate.serverChanged)

        let origin = "http://ha.local"
        #expect(fake.events == [
            .verified(origin: origin, token: token), .tokenSaved(token, origin: origin), .originStored(origin),
        ])
        #expect(store.state.server?.origin == origin)
        #expect(store.state.address == origin)
        #expect(store.state.token.isEmpty)
        #expect(!dump(store).contains(token))
        #expect(store.state.isTokenSaved)
        #expect(!store.state.isVerifying)
        #expect(!store.state.canConnect, "A token has to be entered again")
    }

    @Test(arguments: [
        HomeAssistantVerificationError.tokenRejected, .failed(.unreachable), .failed(.certificate), .failed(.notHomeAssistant),
    ])
    func aFailedVerificationStoresNothing(error: HomeAssistantVerificationError) async throws {
        fake.verificationError.setValue(error)
        let store = try makeStore(saved: oldOrigin)
        await enter("https://new.example", in: store)
        await store.send(.connectTapped)
        await store.receive(\.connectFinished)
        #expect(store.state.failure == .verification(error))
        #expect(fake.events == [.verified(origin: "https://new.example", token: token)])
        try await expectOldServer(in: store)
    }

    /// Nothing may point to the new server while its token is missing, and the old one keeps working.
    @Test func aFailedKeychainLeavesTheServerBeforeUntouched() async throws {
        let store = try makeStore(saved: oldOrigin)
        fake.keychainFails.setValue(true)
        await enter("https://new.example", in: store)
        await store.send(.connectTapped)
        await store.receive(\.connectFinished)
        #expect(store.state.failure == .tokenNotSaved)
        #expect(fake.events == [.verified(origin: "https://new.example", token: token), .tokenNotSaved])
        try await expectOldServer(in: store)
    }

    /// Also checks that the drafts stay for another attempt and that the connection is not told anything.
    private func expectOldServer(in store: TestStoreOf<HomeAssistantSettingsFeature>) async throws {
        await letWorkRun(clock)
        #expect(store.state.server?.origin == oldOrigin)
        #expect(fake.tokens.value == [oldOrigin: "old-token"])
        #expect(!store.state.isVerifying)
        #expect(store.state.address == "https://new.example")
        #expect(store.state.token == token)
        #expect(store.state.canConnect)
        // A delegate action would make `finish` fail in an exhaustive store.
        store.exhaustivity = .on
        await store.finish()
    }

    @Test func nothingElseHappensWhileConnecting() async throws {
        fake.holdVerification()
        let store = try makeStore(saved: oldOrigin)
        await enter("https://new.example", in: store)
        await store.send(.connectTapped)
        try #require(await reached("Verification starts") { fake.events.count == 1 })
        let busy = store.state
        #expect(!busy.canConnect)
        await store.send(.connectTapped)
        await store.send(.addressChanged("https://third.example"))
        await store.send(.tokenChanged("another"))
        await store.send(.removeTapped)
        #expect(store.state == busy)

        fake.finishVerification()
        await store.receive(\.connectFinished)
        #expect(store.state.server?.origin == "https://new.example")
        #expect(fake.tokens.value == ["https://new.example": token])
        #expect(fake.events.count == 3)
    }

    @Test(arguments: [
        ("ftp://ha.local", HomeAssistantAddressError.unsupportedScheme),
        ("http://me:pw@ha.local", .userInfoNotAllowed), ("http://ha.local:port", .invalid),
    ])
    func anUnusableAddressIsExplained(address: String, error: HomeAssistantAddressError) async throws {
        let store = try makeStore(saved: oldOrigin)
        await enter(address, in: store)
        await store.send(.connectTapped)
        #expect(store.state.failure == .address(error))
        #expect(!store.state.isVerifying)
        await store.send(.addressChanged("ha.local"))
        #expect(store.state.failure == nil)
        await letWorkRun(clock)
        #expect(fake.events.isEmpty)
    }

    @Test(arguments: [("ha.local", ""), ("ha.local", "  \n"), ("", "token"), ("  ", "token")])
    func bothFieldsAreNeeded(address: String, token: String) async throws {
        let store = try makeStore()
        await enter(address, token: token, in: store)
        #expect(!store.state.canConnect)
        await store.send(.connectTapped)
        await letWorkRun(clock)
        #expect(!store.state.isVerifying)
        #expect(fake.events.isEmpty)
        await enter("ha.local", token: "token", in: store)
        #expect(store.state.canConnect)
    }

    // MARK: - Unencrypted connections

    @Test func anUnencryptedPublicAddressNeedsAConfirmation() async throws {
        let store = try makeStore()
        await enter("http://ha.example.com:8123", in: store)
        await store.send(.connectTapped)
        #expect(store.state.confirmation == .unencrypted(try server("http://ha.example.com:8123")))
        await letWorkRun(clock)
        #expect(fake.events.isEmpty, "The token must not be sent before the confirmation")

        await store.send(.confirmationDismissed)
        #expect(store.state.confirmation == nil)
        await letWorkRun(clock)
        #expect(fake.events.isEmpty)

        await store.send(.connectTapped)
        await store.send(.confirmationAccepted)
        #expect(store.state.confirmation == nil)
        await store.receive(\.connectFinished)
        #expect(store.state.server?.origin == "http://ha.example.com:8123")
    }

    @Test(arguments: ["http://192.168.1.5", "ha.local", "http://ha.tail1234.ts.net", "https://ha.example.com"])
    func localAndEncryptedAddressesConnectAtOnce(address: String) async throws {
        let store = try makeStore()
        await enter(address, in: store)
        await store.send(.connectTapped)
        #expect(store.state.confirmation == nil)
        await store.receive(\.connectFinished)
        #expect(store.state.server?.origin == (try server(address)).origin)
    }

    @Test func aConfirmationBelongsToTheAddressItWasAskedFor() async throws {
        let store = try makeStore()
        await enter("http://ha.example.com", in: store)
        await store.send(.connectTapped)
        #expect(store.state.confirmation != nil)
        await store.send(.addressChanged("http://other.example.com"))
        #expect(store.state.confirmation == nil)
        await store.send(.confirmationAccepted)
        await letWorkRun(clock)
        #expect(fake.events.isEmpty)
    }

    // MARK: - Saved token

    @Test func thePageLooksForATokenWithoutReadingItIntoState() async throws {
        let store = try makeStore()
        #expect(store.state.address.isEmpty)
        await store.send(.appeared)
        await letWorkRun(clock)
        #expect(!store.state.isTokenSaved)

        let saved = try makeStore(saved: oldOrigin)
        await saved.send(.appeared)
        await saved.receive(.savedTokenChecked(origin: oldOrigin, true))
        #expect(saved.state.address == oldOrigin)
        #expect(saved.state.token.isEmpty)
        #expect(saved.state.isTokenSaved)
        #expect(!dump(saved).contains("old-token"))
    }

    /// The case after importing a backup: the address is there, its token is not.
    @Test(arguments: [true, false])
    func anAddressWithoutAReadableTokenAsksForOne(keychainFails: Bool) async throws {
        let store = try makeStore(saved: oldOrigin)
        fake.tokens.setValue(["http://another.local": "old-token"])
        fake.keychainFails.setValue(keychainFails)
        #expect(store.state.isTokenSaved)
        await store.send(.appeared)
        await store.receive(.savedTokenChecked(origin: oldOrigin, false))
        #expect(!store.state.isTokenSaved)
    }

    @Test(arguments: [
        ("https://old.local", false), ("http://old.local:8123", false), ("http://new.local", false), ("", false),
        ("OLD.local/lovelace", true), ("http://old.local", true),
    ])
    func anotherOriginAsksForAToken(address: String, isSaved: Bool) async throws {
        let store = try makeStore(saved: oldOrigin)
        #expect(store.state.isTokenSaved)
        await store.send(.addressChanged(address))
        #expect(store.state.isTokenSaved == isSaved)
        #expect(!store.state.canConnect, "Without a token there is nothing to verify")
    }

    // MARK: - Removing

    @Test func removingAsksThenDeletesTheTokenAndThenTheAddress() async throws {
        let store = try makeStore(saved: oldOrigin)
        await store.send(.removeTapped)
        #expect(store.state.confirmation == .removal)
        await letWorkRun(clock)
        #expect(fake.events.isEmpty)
        await store.send(.confirmationAccepted)
        await store.receive(\.removeFinished)
        await store.receive(\.delegate.serverChanged)
        #expect(fake.events == [.tokensDeleted, .originStored(nil)])
        #expect(store.state == HomeAssistantSettingsFeature.State())
    }

    @Test func aTokenThatCannotBeDeletedKeepsTheServer() async throws {
        let store = try makeStore(saved: oldOrigin)
        fake.keychainFails.setValue(true)
        await store.send(.removeTapped)
        await store.send(.confirmationAccepted)
        await store.receive(\.removeFinished)
        #expect(fake.events == [.tokensNotDeleted])
        #expect(store.state.failure == .tokenNotRemoved)
        #expect(store.state.server?.origin == oldOrigin)
        #expect(!store.state.isRemoving)
    }
}
