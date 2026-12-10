import Foundation

/// Decides which "Now Playing" notice (if any) a radio item change deserves.
struct RadioNotificationPolicy: Sendable {
    /// `Preferences.allNotificationChangingStation`
    var notifyStationChange: Bool
    /// `Preferences.allNotificationTrack`
    var notifyTrackChange: Bool

    struct Notice: Equatable, Sendable {
        var content: String
        var subtitle: String
    }

    func notice(from old: RadioPlayerItem, to new: RadioPlayerItem) -> Notice? {
        guard new.isPlaying, !new.title.isEmpty else { return nil }
        if notifyStationChange, old.title != new.title {
            return Notice(content: new.title, subtitle: "")
        }
        if notifyTrackChange, old.streamInfo != new.streamInfo, !new.streamInfo.isEmpty {
            return Notice(content: new.title, subtitle: new.streamInfo)
        }
        return nil
    }
}
