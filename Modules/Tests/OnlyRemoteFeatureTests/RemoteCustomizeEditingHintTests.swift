import ComposableArchitecture
import Foundation
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteCustomizeEditingHintTests {
    private let mac = UUID(uuidString: "00000000-0000-0000-0000-000000000E21")!
    private let other = UUID(uuidString: "00000000-0000-0000-0000-000000000E22")!

    private func loaded(defaults: UserDefaults? = nil, macID: UUID? = nil) -> RemoteAppFeature.State {
        withDependencies {
            $0.defaultAppStorage = defaults ?? UserDefaults(suiteName: "customize-hint-\(UUID().uuidString)")!
        } operation: {
            let id = macID ?? mac
            var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
            state.selectedPage = .customize
            state.selectedMacID = id
            state.isForegrounded = false
            state.customize.macID = id
            state.customize.layout = MacCustomizeLayout(macID: id)
            state.customize.storage = .loaded
            return state
        }
    }

    @Test func firstLoadedCustomizeShowsEditingEducationBeforeTheExistingPageTabsHint() {
        let state = loaded()
        #expect(state.didDismissCustomizeEditingHint == false)
        #expect(state.showsCustomizeEditingHint)
        #expect(state.showsPageTabBarHint == false)
        var otherPage = state
        otherPage.selectedPage = .controls
        #expect(otherPage.showsCustomizeEditingHint == false)
        #expect(otherPage.showsPageTabBarHint)
    }

    @Test(arguments: ["no-mac", "loading", "unreadable", "other-page", "editing"])
    func hintIsHiddenUntilTheCustomizePageIsEditableAndNotEditing(condition: String) {
        var state = loaded()
        switch condition {
        case "no-mac": state.selectedMacID = nil; state.customize.macID = nil; state.customize.layout = nil
        case "loading": state.customize.storage = .notLoaded
        case "unreadable": state.customize.storage = .unreadable
        case "other-page": state.selectedPage = .controls
        default: state.customize.isEditing = true
        }
        #expect(state.showsCustomizeEditingHint == false)
        #expect(state.didDismissCustomizeEditingHint == false)
    }

    @Test func explicitAcknowledgementPersistsAcrossMacsAndRecreatedAppStateOnThisDevice() async throws {
        let defaults = try #require(UserDefaults(suiteName: "customize-hint-persistence-\(UUID().uuidString)"))
        let store = TestStore(initialState: loaded(defaults: defaults)) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customizeEditingHintDismissed)
        #expect(store.state.didDismissCustomizeEditingHint)
        #expect(store.state.showsCustomizeEditingHint == false)
        #expect(store.state.showsPageTabBarHint)
        #expect(defaults.bool(forKey: "onlyremoteDidDismissCustomizeEditingHint"))
        let recreated = loaded(defaults: defaults, macID: other)
        #expect(recreated.didDismissCustomizeEditingHint)
        #expect(recreated.showsCustomizeEditingHint == false)
        #expect(loaded().showsCustomizeEditingHint)  // Independent device/preferences remain unacknowledged.
    }

    @Test(arguments: [false, true])
    func successfulLongPressOrAccessibleEditConsumesTheEducation(accessibleEdit: Bool) async {
        let store = TestStore(initialState: loaded()) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customize(accessibleEdit ? .editTapped : .longPressRecognized))
        await store.finish()
        #expect(store.state.customize.isEditing)
        #expect(store.state.didDismissCustomizeEditingHint)
        #expect(store.state.showsCustomizeEditingHint == false)
    }

    @Test func pageTabsEducationWaitsUntilCustomizeEditingFinishes() async {
        let store = TestStore(initialState: loaded()) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customize(.longPressRecognized))
        await store.finish()
        #expect(store.state.didDismissCustomizeEditingHint)
        #expect(store.state.showsCustomizeEditingHint == false)
        #expect(store.state.showsPageTabBarHint == false)
        await store.send(.customize(.backgroundTapped))
        await store.finish()
        #expect(store.state.customize.isEditing == false)
        #expect(store.state.showsPageTabBarHint)
    }

    @Test(arguments: [false, true])
    func rejectedEditAttemptsDoNotAcknowledgeTheHint(accessibleEdit: Bool) async {
        var state = loaded()
        state.customize.storage = .unreadable
        let store = TestStore(initialState: state) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customize(accessibleEdit ? .editTapped : .longPressRecognized))
        await store.finish()
        #expect(store.state.customize.isEditing == false)
        #expect(store.state.didDismissCustomizeEditingHint == false)
    }
}
