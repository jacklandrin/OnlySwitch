import RemoteCore
import SwiftUI
import UIKit

/// A wide Radio Player, Apple Music or Spotify module: artwork, titles and transport, like OnlyControl's wide card.
/// Only the transport buttons are interactive; edit mode is shielded by `RemoteCustomizeEditChrome`.
struct RemoteCustomizeMediaModule: View {
    let presentation: RemoteCustomizeMediaPresentation
    let descriptor: RemoteControlDescriptor?
    let onCommand: (RemoteMediaCommand) -> Void
    var onEdit: (() -> Void)?

    var body: some View {
        // A wide cell is one row tall; large text falls back to a single row with play/pause only.
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 4) {
                MediaHeader(presentation: presentation, descriptor: descriptor)
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    MediaTransport(presentation: presentation, commands: nil, onCommand: onCommand)
                }
            }
            HStack(spacing: 6) {
                MediaHeader(presentation: presentation, descriptor: descriptor, showsArtwork: false)
                MediaTransport(presentation: presentation, commands: [.playPause], onCommand: onCommand)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(RemoteCustomizeModuleSurface())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: presentation.title))
        .accessibilityValue(Text(verbatim: presentation.accessibilityValue))
        .accessibilityActions {
            if let onEdit { Button("Edit", action: onEdit) }
        }
    }
}

private struct MediaHeader: View {
    let presentation: RemoteCustomizeMediaPresentation
    let descriptor: RemoteControlDescriptor?
    var showsArtwork = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var artworkSide = 34.0

    var body: some View {
        HStack(spacing: 8) {
            if showsArtwork {
                MediaArtwork(data: presentation.artworkData, descriptor: descriptor)
                    .equatable()
                    .frame(width: artworkSide, height: artworkSide)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: presentation.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if presentation.showsStatusBadge, let tile = presentation.tile {
                    ControlTileStatusBadge(presentation: tile, reduceMotion: reduceMotion)
                } else if let subtitle = presentation.subtitle {
                    Text(verbatim: subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Decodes the thumbnail only when its bytes change, not on every 3-second status push.
private struct MediaArtwork: View, Equatable {
    let data: Data?
    let descriptor: RemoteControlDescriptor?

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let descriptor {
                ControlTileIconView(icon: descriptor.icon, isShortcut: false, tint: .accentColor)
                    .padding(6)
            } else {
                Image(systemName: "music.note").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary, in: .rect(cornerRadius: 8, style: .continuous))
        .clipShape(.rect(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.data == rhs.data && lhs.descriptor == rhs.descriptor }
}

private struct MediaTransport: View {
    let presentation: RemoteCustomizeMediaPresentation
    /// `nil` shows every advertised command.
    let commands: Set<RemoteMediaCommand>?
    let onCommand: (RemoteMediaCommand) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 0) {
            ForEach(presentation.transports.filter { commands?.contains($0.command) ?? true }) { transport in
                Button(transport.title, systemImage: transport.symbol) { onCommand(transport.command) }
                    .labelStyle(.iconOnly)
                    .font(.callout)
                    .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 44 : 36,
                           minHeight: dynamicTypeSize.isAccessibilitySize ? 44 : 30)
                    .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(presentation.isEnabled ? Color.primary : Color.secondary)
        .disabled(presentation.isEnabled == false)
    }
}

#Preview {
    RemoteCustomizeMediaModule(
        presentation: .init(
            fallbackTitle: "Radio Player",
            status: .init(id: .radioPlayer, isAvailable: true, unavailableReason: nil, isOn: true,
                          secondaryInformation: "Jazz FM", isProcessing: false, revision: 1, updatedAt: .now,
                          media: .init(title: "Jazz FM", subtitle: "Live", isPlaying: true,
                                       commands: [.playPause, .next, .previous], access: .notRequired, artwork: nil)),
            tile: nil, canOperate: true
        ),
        descriptor: nil,
        onCommand: { _ in }
    )
    .frame(width: 180, height: 84)
    .padding()
}
