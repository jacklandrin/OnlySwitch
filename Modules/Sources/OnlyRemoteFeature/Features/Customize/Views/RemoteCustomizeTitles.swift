import SwiftUI

extension RemoteCustomizeModuleSize {
    var title: LocalizedStringKey {
        switch self {
        case .small: "Small"
        case .wide: "Wide"
        case .banner: "Full Width"
        }
    }
}

extension RemoteCustomizeModuleCategory {
    var title: LocalizedStringKey {
        switch self {
        case .controls: "Controls"
        case .soundMixer: "Sound Mixer"
        case .brightness: "Brightness"
        case .menuBarSpacing: "Menu Bar Spacing"
        case .systemStatus: "System Status"
        case .agentUsage: "Agent Usage"
        case .homeAssistant: "Home Assistant"
        }
    }
}
