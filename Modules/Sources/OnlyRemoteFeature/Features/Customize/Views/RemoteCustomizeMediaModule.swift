import RemoteCore
import SwiftUI
import UIKit

/// A wide Radio Player, Apple Music, Spotify or Back Noises module: artwork, titles and transport, like OnlyControl's wide card.
/// Only the transport buttons are interactive; edit mode is shielded by `RemoteCustomizeEditChrome`.
struct RemoteCustomizeMediaModule: View {
    let presentation: RemoteCustomizeMediaPresentation
    let descriptor: RemoteControlDescriptor?
    let onCommand: (RemoteMediaCommand) -> Void
    var onEdit: (() -> Void)?

    var body: some View {
        // A wide cell is one square cell tall: about 80 pt on iPhone, more on iPad. The roomy metrics are tried
        // first; then the compact ones; larger text then drops artwork and subtitle, and finally packs title and
        // transport into one row. Previous and next always stay visible.
        ViewThatFits(in: .vertical) {
            twoRows(.roomy)
            twoRows(.compact)
            twoRows(.compact, showsArtwork: false)
            HStack(spacing: 4) {
                MediaHeader(presentation: presentation, descriptor: descriptor, metrics: .compact,
                            showsArtwork: false, showsSubtitle: false)
                MediaTransport(presentation: presentation, metrics: .compact, onCommand: onCommand)
            }
            .padding(MediaMetrics.compact.padding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(RemoteCustomizeModuleSurface())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: presentation.title))
        .accessibilityValue(Text(verbatim: presentation.accessibilityValue))
        .accessibilityActions {
            if let onEdit { Button("Edit", action: onEdit) }
        }
    }

    private func twoRows(_ metrics: MediaMetrics, showsArtwork: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            MediaHeader(presentation: presentation, descriptor: descriptor, metrics: metrics,
                        showsArtwork: showsArtwork, showsSubtitle: showsArtwork)
            Spacer(minLength: 0)
            MediaTransport(presentation: presentation, metrics: metrics, onCommand: onCommand)
                .frame(maxWidth: .infinity)
        }
        .padding(metrics.padding)
    }
}

/// Sizes for the roomy (iPad) and compact (iPhone) wide layouts. Compact fits the 76 pt minimum cell; the
/// 12 pt leading inset keeps artwork inside the surface's 20 pt corners.
private enum MediaMetrics {
    case roomy, compact

    var padding: EdgeInsets {
        switch self {
        case .roomy: EdgeInsets(top: 12, leading: 12, bottom: 8, trailing: 12)
        case .compact: EdgeInsets(top: 8, leading: 12, bottom: 4, trailing: 12)
        }
    }
    var artworkSide: CGFloat { self == .roomy ? 36 : 28 }
    var headerSpacing: CGFloat { self == .roomy ? 12 : 10 }
    var titleFont: Font { self == .roomy ? .subheadline.weight(.semibold) : .footnote.weight(.semibold) }
    var subtitleFont: Font { self == .roomy ? .caption : .caption2 }
    var playFont: Font { self == .roomy ? .title2 : .title3 }
    var skipFont: Font { self == .roomy ? .title3 : .body }
    var buttonSide: CGFloat { self == .roomy ? 44 : 32 }
}

private struct MediaHeader: View {
    let presentation: RemoteCustomizeMediaPresentation
    let descriptor: RemoteControlDescriptor?
    let metrics: MediaMetrics
    var showsArtwork = true
    var showsSubtitle = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: metrics.headerSpacing) {
            if showsArtwork {
                MediaArtwork(data: presentation.artworkData, descriptor: descriptor)
                    .equatable()
                    .frame(width: artworkSide, height: artworkSide)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: presentation.title)
                    .font(metrics.titleFont)
                    .lineLimit(1)
                if showsSubtitle == false {
                    EmptyView()
                } else if presentation.showsStatusBadge, let tile = presentation.tile {
                    ControlTileStatusBadge(presentation: tile, reduceMotion: reduceMotion)
                } else if let subtitle = presentation.subtitle {
                    Text(verbatim: subtitle)
                        .font(metrics.subtitleFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// Grows with text size so larger text first falls back to the layouts without artwork.
    private var artworkSide: CGFloat {
        dynamicTypeSize > .large ? metrics.artworkSide * 1.25 : metrics.artworkSide
    }
}

/// Decodes the thumbnail only when its bytes change, not on every 3-second status push.
/// Real artwork gets a rounded tile; the fallback control icon is drawn bare, like other modules.
private struct MediaArtwork: View, Equatable {
    let data: Data?
    let descriptor: RemoteControlDescriptor?

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
            } else if let descriptor {
                ControlTileIconView(icon: descriptor.icon, isShortcut: false, tint: .accentColor, side: nil)
            } else {
                Image(systemName: "music.note")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.data == rhs.data && lhs.descriptor == rhs.descriptor }
}

private struct MediaTransport: View {
    let presentation: RemoteCustomizeMediaPresentation
    let metrics: MediaMetrics
    let onCommand: (RemoteMediaCommand) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 4) {
            ForEach(presentation.transports) { transport in
                Button(transport.title, systemImage: transport.symbol) { onCommand(transport.command) }
                    .labelStyle(.iconOnly)
                    .font(transport.command == .playPause ? metrics.playFont : metrics.skipFont)
                    .frame(minWidth: side, minHeight: side)
                    .contentShape(.rect)
                    .foregroundStyle(transport.isEnabled ? Color.primary : Color.secondary.opacity(0.5))
                    .disabled(transport.isEnabled == false)
            }
        }
        .buttonStyle(.plain)
    }

    private var side: CGFloat { dynamicTypeSize.isAccessibilitySize ? 44 : metrics.buttonSide }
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
