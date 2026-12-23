import Foundation
import RemoteCore

struct RemoteHostConfiguration: Equatable, Sendable {
    var displayName: String
    var serviceType = "_onlyswitch._tcp"
    var port: UInt16 = RemotePairingInvitation.defaultPort
}

struct PairingWindow: Equatable, Sendable {
    let code: String
    let expiresAt: Date
}

enum HostStatus: Equatable, Sendable {
    case stopped
    case starting
    case listening(port: UInt16)
    case failed(String)
}

enum RemoteHostEvent: Equatable, Sendable {
    case statusChanged(HostStatus)
    case pairingChanged(PairingWindow?)
    case devicesChanged([PairedRemoteDevice])
    case connectionCountChanged(Int)
}

struct RemotePeerDeadlines: Equatable, Sendable {
    var handshake: Duration = .seconds(15)
    var stage: Duration = .seconds(5)
    var idle: Duration = .seconds(120)
}
