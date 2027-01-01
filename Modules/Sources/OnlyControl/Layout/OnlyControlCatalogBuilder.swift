import Defines
import Extensions
import Foundation
import Switches

public struct OnlyControlCatalogInput: Equatable, Sendable {
    public struct MixerApp: Equatable, Sendable {
        public let bundleID: String
        public let name: String
        public let iconData: Data?
        public init(bundleID: String, name: String, iconData: Data?) {
            self.bundleID = bundleID; self.name = name; self.iconData = iconData
        }
    }

    public struct MixerAvailability: Equatable, Sendable {
        public let apps: [MixerApp]
        public init(apps: [MixerApp]) { self.apps = apps }
    }

    public struct HomeAssistantItem: Equatable, Sendable {
        public let entityID: String
        /// The name in Home Assistant, otherwise the readable entity id.
        public let title: String
        /// Does not depend on the state, which changes without a new catalog.
        public let symbolName: String
        /// `false` for a placed entity that is not ticked in Settings, or that Home Assistant does not have.
        public let isOffered: Bool
        public init(entityID: String, title: String, symbolName: String, isOffered: Bool) {
            self.entityID = entityID; self.title = title; self.symbolName = symbolName; self.isOffered = isOffered
        }
    }

    /// Already filtered by `isHidden`.
    public let controls: [ControlItemViewState]
    /// `nil` when Sound Mixer is disabled.
    public let mixer: MixerAvailability?
    public let isBrightnessAvailable: Bool
    public let hasInternalBattery: Bool
    /// `nil` without a server.
    public let homeAssistant: [HomeAssistantItem]?

    public init(
        controls: [ControlItemViewState],
        mixer: MixerAvailability?,
        isBrightnessAvailable: Bool,
        hasInternalBattery: Bool = false,
        homeAssistant: [HomeAssistantItem]? = nil
    ) {
        self.controls = controls; self.mixer = mixer; self.isBrightnessAvailable = isBrightnessAvailable
        self.hasInternalBattery = hasInternalBattery
        self.homeAssistant = homeAssistant
    }
}

public enum OnlyControlCatalogBuilder {
    public static func build(_ input: OnlyControlCatalogInput) -> [OnlyControlCatalogEntry] {
        var entries = input.controls.map(controlEntry)
        if let mixer = input.mixer {
            entries.append(.init(kind: .soundMixer(.system), title: "System Volume".localized(),
                                 symbolName: "speaker.wave.2.fill", iconData: nil, legacyOrderKey: nil, defaultWeight: 0))
            var seen = Set<String>()
            for app in mixer.apps where seen.insert(app.bundleID).inserted {
                entries.append(.init(kind: .soundMixer(.app(bundleID: app.bundleID)), title: app.name,
                                     symbolName: "app", iconData: app.iconData, legacyOrderKey: nil, defaultWeight: 0))
            }
        }
        if input.isBrightnessAvailable {
            entries.append(.init(kind: .brightness, title: "Brightness".localized(), symbolName: "sun.max.fill",
                                 iconData: nil, legacyOrderKey: nil, defaultWeight: 0))
        }
        entries.append(.init(kind: .menuBarSpacing, title: "Menu Bar Spacing".localized(),
                             symbolName: "arrow.left.and.right.square", iconData: nil, legacyOrderKey: nil,
                             defaultWeight: 0))
        entries.append(.init(kind: .agentUsage(.claude), title: "Claude Usage".localized(), symbolName: "sparkle",
                             iconData: nil, legacyOrderKey: nil, defaultWeight: 0))
        entries.append(.init(kind: .agentUsage(.codex), title: "Codex Usage".localized(),
                             symbolName: "chevron.left.forwardslash.chevron.right",
                             iconData: nil, legacyOrderKey: nil, defaultWeight: 0))
        for metric in OnlyControlStatusMetric.allCases where metric != .battery || input.hasInternalBattery {
            entries.append(.init(kind: .systemStatus(metric), title: metric.titleKey.localized(),
                                 symbolName: metric.symbolName, iconData: nil, legacyOrderKey: nil, defaultWeight: 0))
        }
        entries += (input.homeAssistant ?? []).map { item in
            .init(kind: .homeAssistant(entityID: item.entityID), title: item.title, symbolName: item.symbolName,
                  iconData: nil, legacyOrderKey: nil, defaultWeight: 0, isOffered: item.isOffered)
        }
        return entries
    }

    private static func controlEntry(_ item: ControlItemViewState) -> OnlyControlCatalogEntry {
        let legacyKey: String
        let kind: OnlyControlModuleKind
        switch item.unitType {
        case .builtIn:
            legacyKey = "switch-" + item.id
            if let type = UInt64(item.id).flatMap(SwitchType.init(legacyIdentifier:)),
               let source = OnlyControlMediaSource(switchType: type) {
                kind = .mediaPlayer(source)
            } else {
                kind = .control(.init(unit: .builtIn, id: item.id))
            }
        case .shortcuts:
            legacyKey = "shortcuts-" + item.id
            kind = .control(.init(unit: .shortcut, id: item.id))
        case .evolution:
            legacyKey = "evolution-" + item.id
            kind = .control(.init(unit: .evolution, id: item.id))
        }
        return .init(kind: kind, title: item.title, symbolName: nil, iconData: item.iconData,
                     legacyOrderKey: legacyKey, defaultWeight: item.weight)
    }
}

public extension OnlyControlStatusMetric {
    /// Existing localization keys.
    var titleKey: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "Memory"
        case .disk: "Disk"
        case .network: "Network"
        case .battery: "Battery"
        }
    }

    var symbolName: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "rectangle.3.group"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .battery: "battery.100percent"
        }
    }
}
