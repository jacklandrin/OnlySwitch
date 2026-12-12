import Foundation
import RemoteCore

/// The Pomodoro timer's running phase, parsed from the Mac's `secondaryInformation`.
///
/// The Mac sends `"w-MM:SS"` (work) or `"r-MM:SS"` (rest) with ASCII digits while the timer runs and `""`
/// otherwise. `anchor` is `RemoteControlStatus.updatedAt`: the Mac stamps it when it builds the snapshot that
/// holds the remaining time, so `anchor + remaining` is the moment the phase ends. It is a Mac wall-clock time,
/// so a large clock difference between the devices would shift the countdown; both normally sync with network time.
struct RemotePomodoroCountdown: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case work
        case rest
    }

    static let controlID = RemoteControlID(kind: .builtIn, value: "262144")

    let phase: Phase
    let endsAt: Date

    init(phase: Phase, endsAt: Date) {
        self.phase = phase
        self.endsAt = endsAt
    }

    init?(controlID: RemoteControlID, secondaryInformation: String?, anchor: Date) {
        guard controlID == Self.controlID, let text = secondaryInformation,
              let remaining = Self.parse(text) else { return nil }
        self.init(phase: remaining.phase, endsAt: anchor.addingTimeInterval(remaining.seconds))
    }

    init?(status: RemoteControlStatus) {
        self.init(controlID: status.id, secondaryInformation: status.secondaryInformation, anchor: status.updatedAt)
    }

    private static func parse(_ text: String) -> (phase: Phase, seconds: TimeInterval)? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 1 else { return nil }
        let phase: Phase
        switch parts[0] {
        case "w": phase = .work
        case "r": phase = .rest
        default: return nil
        }
        let clock = parts[1].split(separator: ":", omittingEmptySubsequences: false)
        guard clock.count == 2,
              let minutes = number(clock[0], maxDigits: 4), clock[0].count >= 2,
              let seconds = number(clock[1], maxDigits: 2), clock[1].count == 2, seconds < 60
        else { return nil }
        return (phase, TimeInterval(minutes * 60 + seconds))
    }

    /// ASCII digits only; `Int(_:)` would also accept a sign.
    private static func number(_ text: Substring, maxDigits: Int) -> Int? {
        guard (1...maxDigits).contains(text.count), text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(text)
    }

    /// Remaining whole seconds at `date`, never negative.
    func remainingSeconds(at date: Date) -> Int {
        max(0, Int(endsAt.timeIntervalSince(date).rounded(.up)))
    }
}

extension RemotePomodoroCountdown.Phase {
    var title: String {
        switch self {
        case .work: String(localized: "Work")
        case .rest: String(localized: "Rest")
        }
    }

    var symbolName: String {
        switch self {
        case .work: "brain.head.profile"
        case .rest: "cup.and.saucer.fill"
        }
    }
}
