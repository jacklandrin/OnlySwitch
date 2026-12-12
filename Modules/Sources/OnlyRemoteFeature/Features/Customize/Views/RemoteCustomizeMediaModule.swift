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
        // A wide cell is a square-cell row tall (about 80 pt on iPhone). Larger text first drops the artwork and
        // subtitle, then packs title and transport into one row; previous and next always stay visible.
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 2) {
                MediaHeader(presentation: presentation, descriptor: descriptor)
                Spacer(minLength: 0)
                MediaTransport(presentation: presentation, onCommand: onCommand)
                    .frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 2) {
                MediaHeader(presentation: presentation, descriptor: descriptor, showsArtwork: false, showsSubtitle: false)
                Spacer(minLength: 0)
                MediaTransport(presentation: presentation, onCommand: onCommand)
                    .frame(maxWidth: .infinity)
            }
            HStack(spacing: 4) {
                MediaHeader(presentation: presentation, descriptor: descriptor, showsArtwork: false, showsSubtitle: false)
                MediaTransport(presentation: presentation, onCommand: onCommand)
            }
        }
        .padding(8)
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
    var showsSubtitle = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var artworkSide = 30.0

    var body: some View {
        HStack(spacing: 8) {
            if showsArtwork {
                MediaArtwork(data: presentation.artworkData, descriptor: descriptor)
                    .equatable()
                    .frame(width: artworkSide, height: artworkSide)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: presentation.title)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                if showsSubtitle == false {
                    EmptyView()
                } else if presentation.showsStatusBadge, let tile = presentation.tile {
                    ControlTileStatusBadge(presentation: tile, reduceMotion: reduceMotion)
                } else if let subtitle = presentation.subtitle {
                    Text(verbatim: subtitle)
                        .font(.caption2)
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
    let onCommand: (RemoteMediaCommand) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 0) {
            ForEach(presentation.transports) { transport in
                Button(transport.title, systemImage: transport.symbol) { onCommand(transport.command) }
                    .labelStyle(.iconOnly)
                    .font(transport.command == .playPause ? .body : .callout)
                    .frame(maxWidth: 44)
                    .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 44 : 32,
                           minHeight: dynamicTypeSize.isAccessibilitySize ? 44 : 28)
                    .contentShape(.rect)
                    .foregroundStyle(transport.isEnabled ? Color.primary : Color.secondary.opacity(0.5))
                    .disabled(transport.isEnabled == false)
            }
        }
        .buttonStyle(.plain)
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
