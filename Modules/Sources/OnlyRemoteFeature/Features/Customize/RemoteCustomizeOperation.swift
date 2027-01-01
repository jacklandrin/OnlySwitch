import RemoteCore

/// A user action on a placed module. The root forwards it to the tab that owns the module, so that
/// tab's send path, confirmation and Plus gate apply unchanged.
enum RemoteCustomizeOperation: Equatable, Sendable {
    case controlTapped(RemoteControlID)
    case mediaCommand(RemoteControlID, RemoteMediaCommand)
    case agentUsageRefreshTapped(RemoteCustomizeAgent)
    /// `target` is `RemoteSoundMixerFeature.systemKey` or an app id; `value` is 0...100.
    case volumeChanged(target: String, value: Double)
    case volumeCommitted(target: String)
    case muteToggled(appID: String)
    /// `level` is 0...1.
    case brightnessChanged(displayID: UInt32, level: Double)
    case brightnessCommitted(displayID: UInt32)
    /// Whole points.
    case menuBarSpacingChanged(Int)
    case menuBarSpacingCommitted
    case homeAssistantAction(entityID: String, RemoteHomeAssistantCommand.Action)
    /// `percent` is 0...100.
    case homeAssistantBrightnessChanged(entityID: String, percent: Double)
    case homeAssistantBrightnessCommitted(entityID: String)
}
