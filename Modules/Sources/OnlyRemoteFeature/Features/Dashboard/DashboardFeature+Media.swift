import ComposableArchitecture
import RemoteCore

extension DashboardFeature {
    /// A transport tap on a wide media module. A 1.13 Mac advertises its commands in `status.media`;
    /// an older Mac (no `media`) only supports play/pause through the existing toggle.
    func startMediaCommand(_ id: RemoteControlID, command: RemoteMediaCommand, state: inout State) -> Effect<Action> {
        guard id.isMediaPlayer, state.canTrigger(id),
              let descriptor = state.descriptors[id: id], descriptor.behavior == .player,
              let macID = state.selectedMacID, let sessionID = state.activeSessionID else { return .none }
        let status = state.statuses[id]?.value
        let action: RemoteControlAction
        if let media = status?.media {
            guard media.commands.contains(command) else { return .none }
            action = .media(command)
        } else if command == .playPause {
            action = .setState(!(status?.isOn ?? false))
        } else {
            return .none
        }
        let request = RemoteActionRequest(requestID: uuid(), controlID: id, action: action)
        return sendAction(id, invocation: .init(macID: macID, sessionID: sessionID, request: request), state: &state)
    }
}
