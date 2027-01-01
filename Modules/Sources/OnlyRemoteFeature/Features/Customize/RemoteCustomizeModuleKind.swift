import Foundation
import RemoteCore

/// The tab a Customize module comes from; it owns the module's live state and behavior.
enum RemoteCustomizeModuleCategory: CaseIterable, Hashable, Sendable {
    case controls, soundMixer, brightness, menuBarSpacing, systemStatus, agentUsage, homeAssistant

    /// The Plus feature needed to operate modules of this category; `nil` for free controls.
    var plusFeature: RemotePlusFeature? {
        switch self {
        case .controls, .systemStatus, .agentUsage: nil
        case .soundMixer: .soundMixer
        case .brightness: .brightness
        case .menuBarSpacing: .menuBarSpacing
        case .homeAssistant: .homeAssistant
        }
    }
}

/// One placeable module. `persistentID` is a persistence contract; never change its format.
enum RemoteCustomizeModuleKind: Hashable, Sendable {
    case control(RemoteControlID)
    case systemVolume
    case appVolume(appID: String)
    case brightness(displayID: UInt32)
    case menuBarSpacing
    case systemStatus(SystemMonitorMetric)
    case agentUsage(RemoteCustomizeAgent)
    /// The Home Assistant entity id, for example `light.desk_lamp`.
    case homeAssistant(entityID: String)

    init?(persistentID: String) {
        if let rest = persistentID.droppingPrefix("control.") {
            let parts = rest.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let kind = RemoteControlID.Kind(rawValue: String(parts[0])),
                  parts[1].isEmpty == false else { return nil }
            self = .control(RemoteControlID(kind: kind, value: String(parts[1])))
        } else if persistentID == "mixer.system" {
            self = .systemVolume
        } else if let appID = persistentID.droppingPrefix("mixer.app."), appID.isEmpty == false {
            self = .appVolume(appID: appID)
        } else if let raw = persistentID.droppingPrefix("brightness."), let displayID = UInt32(raw) {
            self = .brightness(displayID: displayID)
        } else if persistentID == "menuBarSpacing" {
            self = .menuBarSpacing
        } else if let raw = persistentID.droppingPrefix("status."), let metric = SystemMonitorMetric(rawValue: raw) {
            self = .systemStatus(metric)
        } else if let raw = persistentID.droppingPrefix("usage."), let agent = RemoteCustomizeAgent(rawValue: raw) {
            self = .agentUsage(agent)
        } else if let entityID = persistentID.droppingPrefix("ha."), Self.isEntityID(entityID) {
            self = .homeAssistant(entityID: entityID)
        } else {
            return nil
        }
    }

    /// A domain and an object id around the first dot.
    private static func isEntityID(_ text: String) -> Bool {
        let parts = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { $0.isEmpty == false }
    }

    var persistentID: String {
        switch self {
        case let .control(id): "control.\(id.kind.rawValue).\(id.value)"
        case .systemVolume: "mixer.system"
        case let .appVolume(appID): "mixer.app.\(appID)"
        case let .brightness(displayID): "brightness.\(displayID)"
        case .menuBarSpacing: "menuBarSpacing"
        case let .systemStatus(metric): "status.\(metric.rawValue)"
        case let .agentUsage(agent): "usage.\(agent.rawValue)"
        case let .homeAssistant(entityID): "ha.\(entityID)"
        }
    }

    var category: RemoteCustomizeModuleCategory {
        switch self {
        case .control: .controls
        case .systemVolume, .appVolume: .soundMixer
        case .brightness: .brightness
        case .menuBarSpacing: .menuBarSpacing
        case .systemStatus: .systemStatus
        case .agentUsage: .agentUsage
        case .homeAssistant: .homeAssistant
        }
    }

    var plusFeature: RemotePlusFeature? { category.plusFeature }

    var allowedSizes: [RemoteCustomizeModuleSize] {
        switch self {
        // Media players show their track and transport when wide, so new ones start wide.
        case let .control(id) where id.isMediaPlayer: [.wide, .small]
        case .control, .systemStatus: [.small, .wide]
        case .agentUsage: [.wide, .small]
        // By the domain: whether a light can be dimmed is not known while the Mac is offline.
        case let .homeAssistant(entityID) where entityID.hasPrefix("light."): [.wide, .small, .banner]
        case .homeAssistant: [.small, .wide]
        case .systemVolume, .appVolume, .brightness, .menuBarSpacing: [.wide, .banner]
        }
    }

    var brandImageName: String? {
        if case let .agentUsage(agent) = self { return agent.imageName }
        return nil
    }

    var defaultSize: RemoteCustomizeModuleSize { allowedSizes[0] }

    func clampedSize(_ size: RemoteCustomizeModuleSize) -> RemoteCustomizeModuleSize {
        allowedSizes.contains(size) ? size : defaultSize
    }
}

private extension String {
    func droppingPrefix(_ prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
