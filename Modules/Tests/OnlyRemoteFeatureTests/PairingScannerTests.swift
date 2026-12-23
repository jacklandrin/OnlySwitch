import ComposableArchitecture
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct PairingScannerTests {
    @Test func deniedPermissionNeverActivatesCapture() async {
        let store = TestStore(initialState: PairingScannerFeature.State()) {
            PairingScannerFeature()
        } withDependencies: {
            $0.remoteCamera.requestAccess = { false }
        }
        await store.send(.start) { $0.phase = .requesting }
        await store.receive(.authorized(false)) { $0.phase = .failed }
        await store.send(.detected("late"))
    }

    @Test func acceptsOnlyOneScanAndIgnoresLateResults() async {
        let store = TestStore(initialState: PairingScannerFeature.State()) {
            PairingScannerFeature()
        } withDependencies: {
            $0.remoteCamera.requestAccess = { true }
        }
        await store.send(.start) { $0.phase = .requesting }
        await store.receive(.authorized(true)) { $0.phase = .scanning }
        await store.send(.detected("first")) { $0.phase = .finished("first") }
        await store.send(.detected("second"))
        await store.send(.failed)
        await store.send(.authorized(true))
    }
}
