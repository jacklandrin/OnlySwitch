import ComposableArchitecture
import HomeAssistant
import OnlyControl
import SwiftUI

/// Renders one resolved module of the Controls grid.
struct OnlyControlModuleContent: View {
    let module: OnlyControlResolvedModule
    let store: StoreOf<OnlyControlReducer>

    var body: some View {
        switch module.kind {
        case let .control(ref):
            ControlModuleContent(store: store, id: ref.id, size: module.size)
        case let .mediaPlayer(source):
            NowPlayingCardView(
                store: store.scope(state: \.nowPlaying, action: \.nowPlaying),
                source: source,
                fallbackTitle: module.entry.title,
                size: module.size
            )
        case let .soundMixer(target):
            SoundMixerModuleView(target: target, entry: module.entry, onShowDetails: showDetails)
        case .brightness:
            BrightnessModuleView(
                store: SettingsVM.shared.brightnessStore,
                size: module.size,
                entry: module.entry,
                onShowDetails: showDetails
            )
        case .menuBarSpacing:
            MenuBarSpacingModuleView(
                store: SettingsVM.shared.menuBarSpacingStore,
                entry: module.entry,
                onShowDetails: showDetails
            )
        case let .agentUsage(agent):
            AgentUsageModuleView(agent: agent, size: module.size, entry: module.entry, store: store, onShowDetails: showDetails)
        case let .homeAssistant(entityID):
            if let id = HomeAssistantEntityID(entityID) {
                HomeAssistantModuleView(
                    store: SettingsVM.shared.homeAssistantStore,
                    id: id,
                    size: module.size,
                    isEditing: { store.layout.isEditing },
                    onShowDetails: showDetails
                )
            }
        case let .systemStatus(metric):
            WithPerceptionTracking {
                SystemStatusModuleView(
                    metric: metric,
                    size: module.size,
                    entry: module.entry,
                    snapshot: store.systemMonitor.snapshot,
                    onShowDetails: showDetails
                )
            }
        }
    }

    private func showDetails() {
        store.send(.layout(.moduleActivated(module.kind)))
    }
}
