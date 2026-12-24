import ScreenGuide
import Switches
import Testing
@testable import AppFeature

@MainActor
struct ScreenGuideSwitchClientTests {
    private final class FakeSwitch: SwitchProvider, @unchecked Sendable {
        let type: SwitchType
        weak var delegate: SwitchDelegate?
        var isOn = false, visible = true, error: (any Error)?
        var sets: [Bool] = []

        init(_ type: SwitchType) { self.type = type }
        func currentStatus() async -> Bool { isOn }
        func currentInfo() async -> String { "" }
        func isVisible() -> Bool { visible }
        func operateSwitch(isOn: Bool) async throws {
            sets.append(isOn)
            if let error { throw error }
            self.isOn = isOn
        }
    }

    private func client(_ fake: FakeSwitch, bluetoothIsReadable: Bool = true) -> ScreenGuideSwitchClient {
        .live(
            makeSwitch: { type in type == fake.type ? fake : FakeSwitch(type) }, clock: ContinuousClock(),
            bluetoothIsReadable: { bluetoothIsReadable }
        )
    }

    private func action(_ id: String, _ isOn: Bool = true) -> ScreenGuideAction {
        ScreenGuideAction(switchID: id, title: "", isOn: isOn)
    }

    @Test func destructiveAndUnreliableSwitchesAreNotAllowed() {
        let excluded: Set<SwitchType> = [
            .emptyTrash, .xcodeCache, .emptyPasteboard, .ejectDiscs, .aiCommender, .screenTest, .radioStation, .spotify,
            .applemusic, .backNoises, .muteMicrophone, .dimScreen, .hideWindows, .airPods, .screenSaver, .tailscale,
            .smallLaunchpadIcon,
        ]
        let allowed = Set(ScreenGuideSwitchCatalog.allowed.map(\.type))
        #expect(allowed.count == ScreenGuideSwitchCatalog.allowed.count)
        // A new switch must be put on one side or the other.
        #expect(allowed.union(excluded).union(SwitchType.deprecatedTabVisibilitySwitches) == Set(SwitchType.allCases))
        #expect(allowed.isDisjoint(with: excluded.union(SwitchType.deprecatedTabVisibilitySwitches)))
    }

    @Test func onlyVisibleSwitchesAreOffered() async {
        let fake = FakeSwitch(.trueTone)
        fake.visible = false
        let offered = await client(fake).offered()
        #expect(offered.count == ScreenGuideSwitchCatalog.allowed.count - 1)
        #expect(!offered.contains { $0.id == "trueTone" })
        #expect(fake.sets.isEmpty)
    }

    /// Their names are not taken for an app's, also where this Mac does not have the switch.
    @Test func everySwitchIsKnownAndNoneIsCreatedToTell() async {
        let client = ScreenGuideSwitchClient.live(
            makeSwitch: { type in Issue.record("\(type) must not be created"); return FakeSwitch(type) }, clock: ContinuousClock(),
            bluetoothIsReadable: { true }
        )
        let known = await client.known()
        #expect(known.map(\.id) == ScreenGuideSwitchCatalog.allowed.map(\.type.rawValue))
        #expect(known.map(\.modelName) == ScreenGuideSwitchCatalog.allowed.map(\.modelName))
        #expect(known.allSatisfy { !$0.title.isEmpty })
    }

    @Test func askingCreatesOnlySwitchesWhoseVisibilityVaries() async {
        var created: Set<SwitchType> = []
        let client = ScreenGuideSwitchClient.live(
            makeSwitch: { created.insert($0); return FakeSwitch($0) }, clock: ContinuousClock()
        )
        _ = await client.offered()
        #expect(created == ScreenGuideSwitchCatalog.visibilityDependsOnMac)
    }

    @Test func bluetoothWithoutAccessIsNotReportedAsAlreadyOff() async {
        let fake = FakeSwitch(.bluetooth)
        #expect(await client(fake, bluetoothIsReadable: false).perform(action("bluetooth", false)) == .failed)
        #expect(await client(fake).perform(action("bluetooth", false)) == .alreadySet)
        #expect(fake.sets.isEmpty)
    }

    @Test func aProposalOutsideTheListNeverReachesASwitch() async {
        let fake = FakeSwitch(.emptyTrash)
        #expect(await client(fake).perform(action("emptyTrash")) == .unavailable)
        #expect(await client(fake).perform(action("nonsense")) == .unavailable)
        #expect(fake.sets.isEmpty)
    }

    @Test func changesThroughTheSwitchAndMapsItsErrors() async {
        let fake = FakeSwitch(.lowpowerMode)
        #expect(await client(fake).perform(action("lowpowerMode")) == .changed)
        #expect(await client(fake).perform(action("lowpowerMode")) == .alreadySet)
        fake.error = PrivilegedOperationClientError.notInstalled
        #expect(await client(fake).perform(action("lowpowerMode", false)) == .needsSetup)
        fake.error = PrivilegedOperationClientError.helperRejected
        #expect(await client(fake).perform(action("lowpowerMode", false)) == .failed)
        #expect(fake.sets == [true, false, false])
    }

    @Test func turningOffAnUnreadableSwitchStillSetsIt() async {
        let fake = FakeSwitch(.darkMode)
        #expect(await client(fake).perform(action("darkMode", false)) == .changed)
        #expect(fake.sets == [false])
    }
}
