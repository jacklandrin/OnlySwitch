import ComposableArchitecture
import Extensions
import SwiftUI

/// Media player card for every module size.
public struct NowPlayingCardView: View {
    let store: StoreOf<NowPlayingFeature>
    let source: OnlyControlMediaSource
    let fallbackTitle: String
    let size: OnlyControlModuleSize

    public init(store: StoreOf<NowPlayingFeature>, source: OnlyControlMediaSource, fallbackTitle: String, size: OnlyControlModuleSize) {
        self.store = store
        self.source = source
        self.fallbackTitle = fallbackTitle
        self.size = size
    }

    private var snapshot: NowPlayingSnapshot {
        store.snapshots[source] ?? .idle(source, access: .unavailable)
    }

    public var body: some View {
        let snapshot = snapshot
        Group {
            switch size {
            case .small: smallCard(snapshot)
            case .wide: wideCard(snapshot)
            case .large: largeCard(snapshot)
            case .banner: bannerCard(snapshot)
            }
        }
        // Cross-fade between the per-size layouts while the cell frame springs to its new span.
        .id(size)
        .transition(.opacity)
        .onlyControlModuleBackground()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(fallbackTitle)
    }

    private func artwork(_ snapshot: NowPlayingSnapshot, cornerRadius: CGFloat) -> some View {
        Button {
            if source.requiresAutomation { store.send(.openAppTapped(source)) }
        } label: {
            NowPlayingArtworkView(artwork: snapshot.artwork, source: source, cornerRadius: cornerRadius)
        }
        .buttonStyle(.plain)
        .disabled(!source.requiresAutomation)
        .accessibilityLabel("Open %@".localizeWithFormat(arguments: fallbackTitle))
    }

    private func smallCard(_ snapshot: NowPlayingSnapshot) -> some View {
        artwork(snapshot, cornerRadius: 18)
            .overlay(alignment: .bottomTrailing) {
                NowPlayingTransportButtons(store: store, snapshot: snapshot, showsSkip: false)
                    .padding(6)
            }
    }

    /// Two rows so the title gets the full card width: artwork and titles, then access and transport.
    private func wideCard(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                artwork(snapshot, cornerRadius: 8)
                    .frame(width: 34, height: 34)
                NowPlayingTitles(snapshot: snapshot, fallbackTitle: fallbackTitle)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                NowPlayingAccessRow(store: store, snapshot: snapshot, appName: fallbackTitle, showsExplanation: false)
                Spacer(minLength: 0)
                NowPlayingTransportButtons(store: store, snapshot: snapshot, showsSkip: true, showsPrevious: true, isCompact: true)
            }
        }
        .padding(10)
    }

    private func bannerCard(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack(spacing: 10) {
            artwork(snapshot, cornerRadius: 12)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                NowPlayingTitles(snapshot: snapshot, fallbackTitle: fallbackTitle)
                NowPlayingProgressBar(snapshot: snapshot)
                NowPlayingAccessRow(store: store, snapshot: snapshot, appName: fallbackTitle, showsExplanation: false)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            NowPlayingTransportButtons(store: store, snapshot: snapshot, showsSkip: true, showsPrevious: true)
        }
        .padding(10)
    }

    private func largeCard(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            artwork(snapshot, cornerRadius: 16)
                .frame(maxHeight: 96)
            NowPlayingTitles(snapshot: snapshot, fallbackTitle: fallbackTitle)
            NowPlayingProgressBar(snapshot: snapshot)
            NowPlayingAccessRow(store: store, snapshot: snapshot, appName: fallbackTitle, showsExplanation: true)
            Spacer(minLength: 0)
            NowPlayingTransportButtons(store: store, snapshot: snapshot, showsSkip: true, showsPrevious: true)
                .frame(maxWidth: .infinity)
        }
        .padding(12)
    }
}
