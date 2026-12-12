import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemotePomodoroCountdownTests {
    private static let anchor = Date(timeIntervalSince1970: 1_000)
    private static let pomodoro = RemoteControlID(kind: .builtIn, value: "262144")

    private static func parse(_ text: String?, id: RemoteControlID = pomodoro) -> RemotePomodoroCountdown? {
        RemotePomodoroCountdown(controlID: id, secondaryInformation: text, anchor: anchor)
    }

    @Test(arguments: [
        ("w-25:00", RemotePomodoroCountdown.Phase.work, 1_500.0),
        ("r-05:00", .rest, 300.0),
        ("w-00:00", .work, 0.0),
        ("r-00:07", .rest, 7.0),
        ("w-24:59", .work, 1_499.0),
        ("w-120:05", .work, 7_205.0),
    ])
    func validCountdownEndsAtAnchorPlusRemaining(text: String, phase: RemotePomodoroCountdown.Phase, seconds: Double) throws {
        let countdown = try #require(Self.parse(text))
        #expect(countdown.phase == phase)
        #expect(countdown.endsAt == Self.anchor.addingTimeInterval(seconds))
    }

    @Test(arguments: ["", " ", "n-00:00", "w-25", "w25:00", "w-25:60", "w-5:00", "w-25:5", "W-25:00", "x-25:00", "work-25:00",
                      "w--25:00", "w-+5:00", "w-25:00:00", "w-ab:cd", "w-２５:００", "w-25:00 ", "garbage", "-", "w-"])
    func malformedTextIsRejected(text: String) {
        #expect(Self.parse(text) == nil)
    }

    @Test func missingTextIsRejected() {
        #expect(Self.parse(nil) == nil)
    }

    @Test(arguments: [
        RemoteControlID(kind: .builtIn, value: "2"),
        RemoteControlID(kind: .shortcut, value: "262144"),
        RemoteControlID(kind: .builtIn, value: "8192"),
    ])
    func otherControlsNeverParse(id: RemoteControlID) {
        #expect(Self.parse("w-25:00", id: id) == nil)
    }

    @Test func statusAnchorsToTheMacsSnapshotTime() throws {
        let status = RemoteControlStatus(
            id: Self.pomodoro, isAvailable: true, unavailableReason: nil, isOn: true, secondaryInformation: "r-01:30",
            isProcessing: false, revision: 3, updatedAt: Self.anchor
        )
        let countdown = try #require(RemotePomodoroCountdown(status: status))
        #expect(countdown == .init(phase: .rest, endsAt: Self.anchor.addingTimeInterval(90)))
    }

    @Test func remainingSecondsRoundUpAndNeverGoNegative() {
        let countdown = RemotePomodoroCountdown(phase: .work, endsAt: Self.anchor.addingTimeInterval(90))
        #expect(countdown.remainingSeconds(at: Self.anchor) == 90)
        #expect(countdown.remainingSeconds(at: Self.anchor.addingTimeInterval(0.4)) == 90)
        #expect(countdown.remainingSeconds(at: Self.anchor.addingTimeInterval(89.5)) == 1)
        #expect(countdown.remainingSeconds(at: Self.anchor.addingTimeInterval(200)) == 0)
    }

    @Test func accessibilityValueNamesPhaseAndTime() {
        let countdown = RemotePomodoroCountdown(phase: .work, endsAt: Self.anchor.addingTimeInterval(750))
        #expect(countdown.accessibilityValue(at: Self.anchor) == "Work, 12:30 remaining")
    }

    // MARK: Tile presentation

    private static func descriptor(_ id: RemoteControlID) -> RemoteControlDescriptor {
        .init(id: id, title: "Pomodoro Timer", behavior: .switch, icon: .systemSymbol("timer"), isAvailable: true,
              unavailableReason: nil, isDestructive: false, supportsStatus: true, supportsSecondaryInformation: true)
    }

    private static func presentation(
        id: RemoteControlID = pomodoro, text: String?, isOn: Bool = true, stale: Bool = false,
        connection: DashboardFeature.ConnectionState = .authenticated, inFlight: Bool = false, failure: String? = nil
    ) -> ControlTilePresentation {
        let status = RemoteControlStatus(
            id: id, isAvailable: true, unavailableReason: nil, isOn: isOn, secondaryInformation: text,
            isProcessing: false, revision: 1, updatedAt: anchor
        )
        return ControlTilePresentation(
            descriptor: descriptor(id), status: .init(value: status, isStale: stale), connectionState: connection,
            isRequestInFlight: inFlight, actionFailure: failure
        )
    }

    @Test func runningPomodoroReplacesRawTextWithCountdown() {
        let tile = Self.presentation(text: "w-24:59")
        #expect(tile.pomodoro?.phase == .work)
        #expect(tile.secondaryInformation == nil)
        #expect(tile.accessibilityValue(at: Self.anchor) == "Work, 24:59 remaining")
    }

    @Test func idlePomodoroShowsNoCountdown() {
        let tile = Self.presentation(text: "", isOn: false)
        #expect(tile.pomodoro == nil)
        #expect(tile.accessibilityValue(at: Self.anchor) == "Off")
    }

    @Test func staleOrOfflinePomodoroDoesNotKeepCounting() {
        #expect(Self.presentation(text: "w-24:59", stale: true).pomodoro == nil)
        #expect(Self.presentation(text: "w-24:59", connection: .offline(nil)).pomodoro == nil)
    }

    @Test func pendingOrFailedPomodoroShowsThatStateInsteadOfTheCountdown() {
        let pending = Self.presentation(text: "w-24:59", inFlight: true)
        #expect(pending.pomodoro == nil)
        #expect(pending.accessibilityValue(at: Self.anchor) == "Working")
        let failed = Self.presentation(text: "w-24:59", failure: "Timeout")
        #expect(failed.pomodoro == nil)
        #expect(failed.accessibilityValue(at: Self.anchor) == "Action Failed")
    }

    @Test func otherControlsKeepTheirSecondaryText() {
        let tile = Self.presentation(id: .init(kind: .builtIn, value: "8192"), text: "w-24:59")
        #expect(tile.pomodoro == nil)
        #expect(tile.secondaryInformation == "w-24:59")
    }
}
