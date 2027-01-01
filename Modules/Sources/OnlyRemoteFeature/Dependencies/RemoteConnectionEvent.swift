import Foundation
import Network
import RemoteCore

struct DiscoveredMac: Equatable, Identifiable, Sendable {
    let id: UUID
    let displayName: String
    let endpoint: NWEndpoint
    let protocolVersion: RemoteProtocolVersion
    var lanEndpoint: RemoteDirectEndpoint?
    var tailscaleEndpoint: RemoteDirectEndpoint?
}

enum RemoteConnectionEvent: Equatable, Sendable {
    case persistenceRestored
    case connecting(UUID)
    case sessionStarted(UUID, UUID)
    case authenticated(UUID)
    case offline(UUID, String?)
    case revoked(UUID)
    case catalog(UUID, UInt64, [RemoteControlDescriptor])
    case catalogInvalidated(UUID, UInt64)
    case statusSnapshot(UUID, [RemoteControlStatus])
    case status(UUID, RemoteControlStatus)
    case action(UUID, RemoteActionResult)
    case soundMixer(UUID, RemoteSoundMixerSnapshot)
    case systemMonitor(UUID, SystemMonitorSnapshot)
    case brightness(UUID, RemoteBrightnessSnapshot)
    case menuBarSpacing(UUID, RemoteMenuBarSpacingSnapshot)
    case homeAssistant(UUID, RemoteHomeAssistantSnapshot)
    case homeAssistantResult(UUID, RemoteHomeAssistantCommandResult)
    case trackpad(UUID, RemoteTrackpadStatus)
    case screenshots(UUID, RemoteScreenshotLibrary)
    case skywalkVoice(UUID, RemoteSkywalkVoiceStatus)
    case aphroditeLibraryChanged(UUID, UInt64)
}

enum DiscoveryFailure: Equatable, Sendable {
    case localNetworkAccessNeeded
    case networkUnavailable
    case browserUnavailable
}

enum DiscoveryEvent: Equatable, Sendable {
    case started
    case added(DiscoveredMac)
    case removed(UUID)
    case waiting(DiscoveryFailure)
    case failed(DiscoveryFailure)
}
