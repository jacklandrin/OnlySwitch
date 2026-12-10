import Testing
import Foundation
@testable import AppFeature

struct RadioNotificationPolicyTests {
    private static let stationID = SequentialUUIDs.id(0)
    private static let allEnabled = RadioNotificationPolicy(notifyStationChange: true, notifyTrackChange: true)

    private static func item(title: String = "Jazz FM", info: String = "",
                             phase: OwnPlaybackPhase = .playing, id: UUID = stationID) -> RadioPlayerItem {
        RadioPlayerItem(id: id, title: title, streamURL: "https://radio.example.com/live", streamInfo: info, phase: phase)
    }

    // MARK: - Station change

    @Test func stationTitleChangeWhilePlayingNotifiesWhenEnabled() {
        let old = Self.item(title: "Jazz FM", info: "Old song")
        let new = Self.item(title: "Rock FM", info: "", phase: .connecting, id: SequentialUUIDs.id(1))
        #expect(Self.allEnabled.notice(from: old, to: new) == .init(content: "Rock FM", subtitle: ""))
    }

    struct StationCase: Sendable {
        var stationEnabled: Bool
        var newTitle: String
        var phase: OwnPlaybackPhase
    }

    @Test(arguments: [
        StationCase(stationEnabled: true, newTitle: "Rock FM", phase: .idle),     // not playing
        StationCase(stationEnabled: true, newTitle: "Rock FM", phase: .failed),   // not playing
        StationCase(stationEnabled: false, newTitle: "Rock FM", phase: .playing), // disabled
        StationCase(stationEnabled: true, newTitle: "", phase: .playing)          // empty title
    ])
    func noStationNoticeWhenNotPlayingOrDisabledOrEmpty(_ testCase: StationCase) {
        let policy = RadioNotificationPolicy(notifyStationChange: testCase.stationEnabled, notifyTrackChange: true)
        let old = Self.item(title: "Jazz FM", phase: testCase.phase)
        let new = Self.item(title: testCase.newTitle, phase: testCase.phase, id: SequentialUUIDs.id(1))
        #expect(policy.notice(from: old, to: new) == nil)
    }

    // MARK: - Track change

    @Test func trackInfoChangeNotifiesWithStationTitle() {
        let old = Self.item(info: "Artist - First")
        let new = Self.item(info: "Artist - Second")
        #expect(Self.allEnabled.notice(from: old, to: new) == .init(content: "Jazz FM", subtitle: "Artist - Second"))
    }

    @Test func firstTrackInfoAfterConnectingNotifies() {
        let old = Self.item(info: "", phase: .buffering)
        let new = Self.item(info: "Artist - Song", phase: .playing)
        #expect(Self.allEnabled.notice(from: old, to: new) == .init(content: "Jazz FM", subtitle: "Artist - Song"))
    }

    struct TrackCase: Sendable {
        var trackEnabled: Bool
        var title: String
        var newInfo: String
        var phase: OwnPlaybackPhase
    }

    @Test(arguments: [
        TrackCase(trackEnabled: false, title: "Jazz FM", newInfo: "Song", phase: .playing), // disabled
        TrackCase(trackEnabled: true, title: "Jazz FM", newInfo: "Song", phase: .idle),     // not playing
        TrackCase(trackEnabled: true, title: "Jazz FM", newInfo: "", phase: .playing),      // info cleared
        TrackCase(trackEnabled: true, title: "", newInfo: "Song", phase: .playing)          // no station title
    ])
    func noTrackNoticeWhenDisabledNotPlayingOrEmpty(_ testCase: TrackCase) {
        let policy = RadioNotificationPolicy(notifyStationChange: true, notifyTrackChange: testCase.trackEnabled)
        let old = Self.item(title: testCase.title, info: "Previous", phase: testCase.phase)
        let new = Self.item(title: testCase.title, info: testCase.newInfo, phase: testCase.phase)
        #expect(policy.notice(from: old, to: new) == nil)
    }

    // MARK: - De-duplication

    @Test func sameValuesProduceNoNotice() {
        let item = Self.item(info: "Artist - Song")
        #expect(Self.allEnabled.notice(from: item, to: item) == nil)
    }

    @Test func phaseChangeAloneProducesNoNotice() {
        let old = Self.item(info: "Artist - Song", phase: .buffering)
        let new = Self.item(info: "Artist - Song", phase: .playing)
        #expect(Self.allEnabled.notice(from: old, to: new) == nil)
    }
}
