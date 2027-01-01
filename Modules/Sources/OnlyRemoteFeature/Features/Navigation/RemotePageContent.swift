import ComposableArchitecture
import SwiftUI

/// The view for a single page, scoped from the root store.
struct RemotePageContent: View {
    let store: StoreOf<RemoteAppFeature>
    let page: RemoteAppPage

    var body: some View {
        switch page {
        case .customize:
            RemoteCustomizeView(
                store: store.scope(state: \.customize, action: \.customize),
                dashboard: store.scope(state: \.dashboard, action: \.dashboard),
                soundMixer: store.scope(state: \.soundMixer, action: \.soundMixer),
                brightness: store.scope(state: \.brightness, action: \.brightness),
                menuBarSpacing: store.scope(state: \.menuBarSpacing, action: \.menuBarSpacing),
                systemMonitor: store.scope(state: \.systemMonitor, action: \.systemMonitor),
                codexUsage: store.scope(state: \.codexUsage, action: \.codexUsage),
                claudeUsage: store.scope(state: \.claudeUsage, action: \.claudeUsage),
                homeAssistant: store.scope(state: \.homeAssistant, action: \.homeAssistant),
                isEntitled: store.plusAccess.canAccess,
                showsEditingHint: store.showsCustomizeEditingHint,
                dismissEditingHint: { store.send(.customizeEditingHintDismissed) }
            )
            .ignoresSafeArea(edges: .bottom)
        case .controls:
            DashboardView(store: store.scope(state: \.dashboard, action: \.dashboard))
                .ignoresSafeArea(edges: .bottom)
        case .trackpad:
            RemoteTrackpadView(store: store.scope(state: \.trackpad, action: \.trackpad))
                .ignoresSafeArea(edges: .bottom)
        case .systemMonitor:
            RemoteSystemMonitorView(store: store.scope(state: \.systemMonitor, action: \.systemMonitor))
                .ignoresSafeArea(edges: .bottom)
        case .soundMixer:
            RemoteSoundMixerView(store: store.scope(state: \.soundMixer, action: \.soundMixer))
                .ignoresSafeArea(edges: .bottom)
        case .brightness:
            RemoteBrightnessView(store: store.scope(state: \.brightness, action: \.brightness))
                .ignoresSafeArea(edges: .bottom)
        case .menuBarSpacing:
            RemoteMenuBarSpacingView(store: store.scope(state: \.menuBarSpacing, action: \.menuBarSpacing))
                .ignoresSafeArea(edges: .bottom)
        case .homeAssistant:
            RemoteHomeAssistantView(store: store.scope(state: \.homeAssistant, action: \.homeAssistant))
                .ignoresSafeArea(edges: .bottom)
        case .screenshots:
            RemoteScreenshotsView(store: store.scope(state: \.screenshots, action: \.screenshots))
                .ignoresSafeArea(edges: .bottom)
        case .codexUsage:
            RemoteCodexUsageView(store: store.scope(state: \.codexUsage, action: \.codexUsage))
                .ignoresSafeArea(edges: .bottom)
        case .claudeUsage:
            RemoteClaudeUsageView(store: store.scope(state: \.claudeUsage, action: \.claudeUsage))
                .ignoresSafeArea(edges: .bottom)
        case .aphrodite:
            RemoteAphroditeView(store: store.scope(state: \.aphrodite, action: \.aphrodite))
                .ignoresSafeArea(edges: .bottom)
        }
    }
}
