import Foundation
import RemoteCore

/// The tab a Customize module comes from; it owns the module's live state and behavior.
enum RemoteCustomizeModuleCategory: CaseIterable, Hashable, Sendable {
    case controls, soundMixer, brightness, menuBarSpacing, systemStatus, agentUsage

    /// The Plus feature needed to operate modules of this category; `nil` for free controls.
    var plusFeature: RemotePlusFeature? {
        switch self {
        case .controls, .systemStatus, .agentUsage: nil
        case .soundMixer: .soundMixer
        case .brightness: .brightness
        case .menuBarSpacing: .menuBarSpacing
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
        } else {
            return nil
        }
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
        }
    }

    var plusFeature: RemotePlusFeature? { category.plusFeature }

    var allowedSizes: [RemoteCustomizeModuleSize] {
        switch self {
        // Media players show their track and transport when wide, so new ones start wide.
        case let .control(id) where id.isMediaPlayer: [.wide, .small]
        case .control, .systemStatus: [.small, .wide]
        case .agentUsage: [.wide, .small]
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
