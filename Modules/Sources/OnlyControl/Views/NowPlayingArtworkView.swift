import AppKit
import SwiftUI

/// Artwork from image data, a remote URL or a symbol, with a per-source default.
struct NowPlayingArtworkView: View {
    let artwork: NowPlayingArtwork?
    let source: OnlyControlMediaSource
    var cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            switch artwork {
            case let .image(data):
                if let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    placeholder(symbol: source.defaultSymbol)
                }
            case let .remote(url):
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder(symbol: source.defaultSymbol)
                    }
                }
            case let .symbol(name):
                placeholder(symbol: name)
            case nil:
                placeholder(symbol: source.defaultSymbol)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    private func placeholder(symbol: String) -> some View {
        ZStack {
            LinearGradient(colors: [.accentColor.opacity(0.55), .accentColor.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.white.opacity(0.9))
        }
    }
}

extension OnlyControlMediaSource {
    /// Fallback artwork symbol when a player has no artwork.
    var defaultSymbol: String {
        switch self {
        case .radio: "radio"
        case .appleMusic: "music.note"
        case .spotify: "music.note.list"
        case .backgroundNoise: "ear.and.waveform"
        }
    }
}
