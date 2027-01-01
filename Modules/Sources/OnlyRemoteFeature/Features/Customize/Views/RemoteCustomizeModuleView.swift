import ComposableArchitecture
import SwiftUI

/// Renders one module from the state of the tab that owns it.
struct RemoteCustomizeModuleView: View {
    let module: RemoteCustomizeModule
    let dashboard: StoreOf<DashboardFeature>
    let soundMixer: StoreOf<RemoteSoundMixerFeature>
    let brightness: StoreOf<RemoteBrightnessFeature>
    let menuBarSpacing: StoreOf<RemoteMenuBarSpacingFeature>
    let systemMonitor: StoreOf<RemoteSystemMonitorFeature>
    let codexUsage: StoreOf<RemoteCodexUsageFeature>
    let claudeUsage: StoreOf<RemoteClaudeUsageFeature>
    let homeAssistant: StoreOf<RemoteHomeAssistantFeature>
    let isEntitled: Bool
    var isEditing = false
    let operate: (RemoteCustomizeOperation) -> Void
    let edit: () -> Void

    var body: some View {
        switch module.kind {
        case let .control(id):
            let descriptor = dashboard.state.displayDescriptor(for: id)
            let tile = descriptor.map {
                ControlTilePresentation(
                    descriptor: $0,
                    status: dashboard.statuses[id],
                    connectionState: dashboard.connectionState,
                    isRequestInFlight: dashboard.requestsInFlight.contains(id),
                    actionFailure: dashboard.actionFailures[id]
                )
            }
            let title = descriptor?.localizedTitle ?? module.title ?? String(localized: "Unavailable")
            if module.size == .wide, id.isMediaPlayer {
                RemoteCustomizeMediaModule(
                    presentation: .init(fallbackTitle: title, status: dashboard.statuses[id]?.value,
                                        tile: tile, canOperate: dashboard.state.canTrigger(id)),
                    descriptor: descriptor,
                    onCommand: { operate(.mediaCommand(id, $0)) },
                    onEdit: edit
                )
            } else {
                RemoteCustomizeControlTile(
                    title: title, descriptor: descriptor, presentation: tile, size: module.size,
                    isEnabled: dashboard.state.canTrigger(id),
                    action: { operate(.controlTapped(id)) }, onEdit: edit
                )
            }
        case let .systemStatus(metric):
            RemoteCustomizeStatusModule(
                presentation: RemoteCustomizeStatusPresentation(metric: metric, state: systemMonitor.state),
                size: module.size,
                onEdit: edit
            )
        case let .agentUsage(agent):
            RemoteCustomizeUsageModule(
                presentation: agent == .codex ? .codex(codexUsage.state) : .claude(claudeUsage.state),
                size: module.size,
                isEditing: isEditing,
                onRefresh: { operate(.agentUsageRefreshTapped(agent)) },
                onEdit: edit
            )
        case .systemVolume:
            volume(target: RemoteSoundMixerFeature.systemKey, mute: nil)
        case let .appVolume(appID):
            volume(target: appID, mute: { operate(.muteToggled(appID: appID)) })
        case let .brightness(displayID):
            RemoteCustomizeSliderModule(
                presentation: .brightness(displayID: displayID, fallbackTitle: module.title, state: brightness.state),
                showsPlusBadge: isEntitled == false,
                onChange: { operate(.brightnessChanged(displayID: displayID, level: $0 / 100)) },
                onCommit: { operate(.brightnessCommitted(displayID: displayID)) },
                onEdit: edit
            )
        case .menuBarSpacing:
            RemoteCustomizeSliderModule(
                presentation: .menuBarSpacing(state: menuBarSpacing.state),
                showsPlusBadge: isEntitled == false,
                onChange: { operate(.menuBarSpacingChanged(RemoteMenuBarSpacingFeature.spacing(forSliderValue: $0))) },
                onCommit: { operate(.menuBarSpacingCommitted) },
                onEdit: edit,
                accessibilityStep: RemoteMenuBarSpacingFeature.sliderValue(for: 1)
            )
        case let .homeAssistant(entityID):
            RemoteCustomizeHomeAssistantModule(
                tile: homeAssistant.state.tile(for: entityID, fallbackTitle: module.title),
                size: module.size,
                // Viewing is free, and a sensor can only be viewed.
                showsPlusBadge: isEntitled == false && homeAssistant.state.entity(entityID)?.control != .readOnly,
                onAction: { operate(.homeAssistantAction(entityID: entityID, $0)) },
                onBrightnessChange: { operate(.homeAssistantBrightnessChanged(entityID: entityID, percent: $0)) },
                onBrightnessCommit: { operate(.homeAssistantBrightnessCommitted(entityID: entityID)) },
                onEdit: edit
            )
        }
    }

    private func volume(target: String, mute: (() -> Void)?) -> some View {
        RemoteCustomizeSliderModule(
            presentation: .volume(target: target, fallbackTitle: module.title, state: soundMixer.state),
            showsPlusBadge: isEntitled == false,
            onChange: { operate(.volumeChanged(target: target, value: $0)) },
            onCommit: { operate(.volumeCommitted(target: target)) },
            onToggleMute: mute,
            onEdit: edit
        )
    }
}
