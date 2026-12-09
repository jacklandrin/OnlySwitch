import SwiftUI

/// Elapsed-time bar, interpolated once per second from the captured progress.
struct NowPlayingProgressBar: View {
    let snapshot: NowPlayingSnapshot

    var body: some View {
        if let progress = snapshot.progress, progress.duration > 0 {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ProgressView(value: progress.elapsed(at: context.date, isPlaying: snapshot.isPlaying), total: progress.duration)
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                    .accessibilityHidden(true)
            }
        }
    }
}
