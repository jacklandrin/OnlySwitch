import Extensions
import SwiftUI

/// Title and subtitle, or "Not Playing" / "Not Running" when there is nothing to show.
struct NowPlayingTitles: View {
    let snapshot: NowPlayingSnapshot
    let fallbackTitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(snapshot.title ?? fallbackTitle)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(snapshot.title ?? fallbackTitle)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var subtitle: String {
        if snapshot.access == .appNotRunning { return "Not Running".localized() }
        return snapshot.subtitle ?? (snapshot.title == nil ? "Not Playing".localized() : "")
    }
}
