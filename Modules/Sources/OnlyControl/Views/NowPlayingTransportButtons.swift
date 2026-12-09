import ComposableArchitecture
import Extensions
import SwiftUI

/// Previous, play/pause and next. Buttons for unsupported commands are hidden, not disabled.
struct NowPlayingTransportButtons: View {
    let store: StoreOf<NowPlayingFeature>
    let snapshot: NowPlayingSnapshot
    var showsSkip: Bool
    var showsPrevious = false
    /// Smaller glyphs without the circular background, for cards where the title needs the room.
    var isCompact = false

    var body: some View {
        HStack(spacing: isCompact ? 2 : 8) {
            if showsPrevious, snapshot.commands.contains(.previous) {
                button("Previous".localized(), symbol: "backward.fill", command: .previous)
            }
            if snapshot.commands.contains(.playPause) {
                button(snapshot.isPlaying ? "Pause".localized() : "Play".localized(),
                       symbol: snapshot.isPlaying ? "pause.fill" : "play.fill", command: .playPause)
            }
            if showsSkip, snapshot.commands.contains(.next) {
                button("Next".localized(), symbol: "forward.fill", command: .next)
            }
        }
    }

    private func button(_ title: String, symbol: String, command: NowPlayingCommand) -> some View {
        Button(title, systemImage: symbol) {
            store.send(.commandTapped(command, snapshot.source))
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(isCompact ? .callout : .body)
        .frame(width: isCompact ? 24 : 30, height: isCompact ? 24 : 30)
        .background(isCompact ? AnyShapeStyle(.clear) : AnyShapeStyle(.thinMaterial), in: .circle)
        .contentShape(.circle)
        .help(title)
    }
}
