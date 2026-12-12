import SwiftUI

/// "Work 24:59", counting down locally. Only this view's `Text` ticks; its parent is not re-evaluated each second.
struct RemotePomodoroCountdownView: View {
    enum Style {
        /// Phase symbol and label next to the time, in a capsule like the status badge.
        case badge
        /// The time alone, with the phase symbol, for tight spaces.
        case compact
    }

    let countdown: RemotePomodoroCountdown
    var style: Style = .badge
    var tint: Color = .accentColor

    var body: some View {
        // `Text(timerInterval:)` needs a valid range; a phase that has already ended shows 0:00.
        let now = Date.now
        HStack(spacing: 5) {
            Image(systemName: countdown.phase.symbolName)
            if style == .badge {
                Text(countdown.phase.title)
            }
            Text(timerInterval: min(now, countdown.endsAt)...countdown.endsAt, pauseTime: nil, countsDown: true, showsHours: false)
                .monospacedDigit()
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .foregroundStyle(tint)
        .padding(.horizontal, style == .badge ? 10 : 0)
        .padding(.vertical, style == .badge ? 6 : 0)
        .background {
            if style == .badge { Capsule().fill(tint.opacity(0.14)) }
        }
        // The tile's accessibility value carries "Work, 12:30 remaining"; the visual is hidden like the status badge.
        .accessibilityHidden(true)
    }
}

extension RemotePomodoroCountdown {
    /// For example "Work, 12:30 remaining".
    func accessibilityValue(at date: Date) -> String {
        let seconds = remainingSeconds(at: date)
        let time = String(format: "%d:%02d", seconds / 60, seconds % 60)
        return String(format: String(localized: "%@, %@ remaining"), phase.title, time)
    }
}
