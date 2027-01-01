import Switches

public enum OnlyControlControlUnit: String, Hashable, Sendable {
    case builtIn = "switch", shortcut, evolution
}

public struct OnlyControlControlRef: Hashable, Sendable {
    public let unit: OnlyControlControlUnit
    /// `String(SwitchType.legacyIdentifier)`, Shortcut name, or Evolution UUID string.
    public let id: String
    public init(unit: OnlyControlControlUnit, id: String) { self.unit = unit; self.id = id }
}

public enum OnlyControlMediaSource: String, CaseIterable, Hashable, Sendable {
    case radio, appleMusic, spotify, backgroundNoise

    public init?(switchType: SwitchType) {
        switch switchType {
        case .radioStation: self = .radio
        case .applemusic: self = .appleMusic
        case .spotify: self = .spotify
        case .backNoises: self = .backgroundNoise
        default: return nil
        }
    }

    public var switchType: SwitchType {
        switch self {
        case .radio: .radioStation
        case .appleMusic: .applemusic
        case .spotify: .spotify
        case .backgroundNoise: .backNoises
        }
    }

    /// Plays in a separate app that needs Automation access.
    public var requiresAutomation: Bool { self == .appleMusic || self == .spotify }
}

public enum OnlyControlMixerTarget: Hashable, Sendable {
    case system
    case app(bundleID: String)
}

public enum OnlyControlAgent: String, CaseIterable, Hashable, Sendable { case claude, codex }

/// Mirrors `RemoteCore.SystemMonitorMetric` raw values without depending on RemoteCore.
public enum OnlyControlStatusMetric: String, CaseIterable, Hashable, Sendable {
    case cpu, gpu, memory, disk, network, battery
}

public enum OnlyControlModuleCategory: CaseIterable, Hashable, Sendable {
    case controls, media, sound, display, agentUsage, systemStatus, menuBarSpacing, homeAssistant

    public var titleKey: String {
        switch self {
        case .controls: "Controls"
        case .media: "Media"
        case .sound: "Sound Mixer"
        case .display: "Brightness"
        case .agentUsage: "Agent Usage"
        case .systemStatus: "System Status"
        case .menuBarSpacing: "Menu Bar Spacing"
        case .homeAssistant: "Home Assistant"
        }
    }
}

public enum OnlyControlModuleKind: Hashable, Sendable {
    case control(OnlyControlControlRef)
    case mediaPlayer(OnlyControlMediaSource)
    case soundMixer(OnlyControlMixerTarget)
    case brightness
    case menuBarSpacing
    case agentUsage(OnlyControlAgent)
    case systemStatus(OnlyControlStatusMetric)
    /// The id of a Home Assistant entity, such as `light.desk_lamp`. Its domain is the text before the first dot.
    case homeAssistant(entityID: String)

    /// Persisted in `UserDefaults.Key.onlyControlLayout` and settings backups. Never change the format.
    public var persistentID: String {
        switch self {
        case let .control(ref): "control.\(ref.unit.rawValue).\(ref.id)"
        case let .mediaPlayer(source): "media.\(source.rawValue)"
        case .soundMixer(.system): "mixer.system"
        case let .soundMixer(.app(bundleID)): "mixer.app.\(bundleID)"
        case .brightness: "brightness"
        case .menuBarSpacing: "menuBarSpacing"
        case let .agentUsage(agent): "usage.\(agent.rawValue)"
        case let .systemStatus(metric): "status.\(metric.rawValue)"
        case let .homeAssistant(entityID): "ha.\(entityID)"
        }
    }

    public init?(persistentID id: String) {
        func rest(after prefix: String) -> String? {
            guard id.hasPrefix(prefix) else { return nil }
            let value = String(id.dropFirst(prefix.count))
            return value.isEmpty ? nil : value
        }
        for unit in [OnlyControlControlUnit.builtIn, .shortcut, .evolution] {
            if let value = rest(after: "control.\(unit.rawValue).") {
                self = .control(.init(unit: unit, id: value)); return
            }
        }
        if let value = rest(after: "media."), let source = OnlyControlMediaSource(rawValue: value) {
            self = .mediaPlayer(source); return
        }
        if id == "mixer.system" { self = .soundMixer(.system); return }
        if let bundleID = rest(after: "mixer.app.") { self = .soundMixer(.app(bundleID: bundleID)); return }
        if id == "brightness" { self = .brightness; return }
        if id == "menuBarSpacing" { self = .menuBarSpacing; return }
        if let value = rest(after: "usage."), let agent = OnlyControlAgent(rawValue: value) {
            self = .agentUsage(agent); return
        }
        if let value = rest(after: "status."), let metric = OnlyControlStatusMetric(rawValue: value) {
            self = .systemStatus(metric); return
        }
        // Text before and after the first dot. Whether it is an entity of Home Assistant is not known here.
        if let value = rest(after: "ha."),
           let dot = value.firstIndex(of: "."), dot != value.startIndex, value.index(after: dot) != value.endIndex {
            self = .homeAssistant(entityID: value); return
        }
        return nil
    }

    public var category: OnlyControlModuleCategory {
        switch self {
        case .control: .controls
        case .mediaPlayer: .media
        case .soundMixer: .sound
        case .brightness: .display
        case .menuBarSpacing: .menuBarSpacing
        case .agentUsage: .agentUsage
        case .systemStatus: .systemStatus
        case .homeAssistant: .homeAssistant
        }
    }

    public var allowedSizes: [OnlyControlModuleSize] {
        switch self {
        case .control, .agentUsage, .systemStatus: [.small, .wide, .large]
        case .mediaPlayer: [.small, .wide, .large, .banner]
        case .soundMixer, .menuBarSpacing: [.wide, .banner]
        case .brightness: [.wide, .large, .banner]
        // By domain, because whether a light can be dimmed is not in its id.
        case .homeAssistant: isHomeAssistantLight ? [.small, .wide, .banner] : [.small, .wide]
        }
    }

    public var defaultSize: OnlyControlModuleSize {
        switch self {
        case .control, .systemStatus: .small
        case .mediaPlayer, .soundMixer, .brightness, .menuBarSpacing, .agentUsage: .wide
        case .homeAssistant: isHomeAssistantLight ? .wide : .small
        }
    }

    private var isHomeAssistantLight: Bool {
        guard case let .homeAssistant(entityID) = self else { return false }
        return entityID.hasPrefix("light.")
    }

    public func clampedSize(_ size: OnlyControlModuleSize) -> OnlyControlModuleSize {
        allowedSizes.contains(size) ? size : defaultSize
    }

    /// Controls and players follow Settings → Built-In visibility and are appended automatically
    /// unless the user removed them in edit mode.
    public var isAutoIncluded: Bool {
        switch self {
        case .control, .mediaPlayer: true
        default: false
        }
    }
}
