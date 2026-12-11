import Foundation
import RemoteCore

/// Presentation-only gallery tabs. These do not change persisted module categories or identifiers.
enum RemoteCustomizeGalleryCategory: CaseIterable, Hashable, Identifiable, Sendable {
    case builtIn, evolutions, shortcuts, soundMixer, brightness, systemStatus, agentUsage

    var id: Self { self }

    var title: String {
        switch self {
        case .builtIn: String(localized: "Built-ins")
        case .evolutions: String(localized: "Evolutions")
        case .shortcuts: String(localized: "Shortcuts")
        case .soundMixer: String(localized: "Sound Mixer")
        case .brightness: String(localized: "Brightness")
        case .systemStatus: String(localized: "System Status")
        case .agentUsage: String(localized: "Agent Usage")
        }
    }

    var plusFeature: RemotePlusFeature? {
        switch self {
        case .soundMixer: .soundMixer
        case .brightness: .brightness
        case .builtIn, .evolutions, .shortcuts, .systemStatus, .agentUsage: nil
        }
    }

    func contains(_ kind: RemoteCustomizeModuleKind) -> Bool {
        switch (self, kind) {
        case (.builtIn, .control(let id)): id.kind == .builtIn
        case (.evolutions, .control(let id)): id.kind == .evolution
        case (.shortcuts, .control(let id)): id.kind == .shortcut
        case (.soundMixer, .systemVolume), (.soundMixer, .appVolume): true
        case (.brightness, .brightness), (.systemStatus, .systemStatus), (.agentUsage, .agentUsage): true
        default: false
        }
    }
}
