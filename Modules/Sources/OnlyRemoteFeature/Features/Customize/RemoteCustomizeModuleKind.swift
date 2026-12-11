import Foundation
import RemoteCore

/// The tab a Customize module comes from; it owns the module's live state and behavior.
enum RemoteCustomizeModuleCategory: CaseIterable, Hashable, Sendable {
    case controls, soundMixer, brightness

    /// The Plus feature needed to operate modules of this category; `nil` for free controls.
    var plusFeature: RemotePlusFeature? {
        switch self {
        case .controls: nil
        case .soundMixer: .soundMixer
        case .brightness: .brightness
        }
    }
}

/// One placeable module. `persistentID` is a persistence contract; never change its format.
enum RemoteCustomizeModuleKind: Hashable, Sendable {
    case control(RemoteControlID)
    case systemVolume
    case appVolume(appID: String)
    case brightness(displayID: UInt32)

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
        }
    }

    var category: RemoteCustomizeModuleCategory {
        switch self {
        case .control: .controls
        case .systemVolume, .appVolume: .soundMixer
        case .brightness: .brightness
        }
    }

    var plusFeature: RemotePlusFeature? { category.plusFeature }

    var allowedSizes: [RemoteCustomizeModuleSize] {
        switch self {
        case .control: [.small, .wide]
        case .systemVolume, .appVolume, .brightness: [.wide, .banner]
        }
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
