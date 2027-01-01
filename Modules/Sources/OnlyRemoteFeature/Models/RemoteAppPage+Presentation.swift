import SwiftUI

extension RemoteAppPage {
    var title: LocalizedStringKey {
        switch self {
        case .customize: "Customize"
        case .controls: "Controls"
        case .trackpad: "Trackpad"
        case .systemMonitor: "System Monitor"
        case .soundMixer: "Sound Mixer"
        case .brightness: "Brightness"
        case .menuBarSpacing: "Menu Bar Spacing"
        case .homeAssistant: "Home Assistant"
        case .screenshots: "Screenshots & Record"
        case .codexUsage: "Codex Usage"
        case .claudeUsage: "Claude Usage"
        case .aphrodite: "Aphrodite"
        }
    }

    var tabSymbol: String? {
        switch self {
        case .customize: "square.grid.2x2"
        case .controls: "switch.2"
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .systemMonitor: "waveform.path.ecg"
        case .soundMixer: "slider.horizontal.3"
        case .brightness: "sun.max"
        case .menuBarSpacing: "arrow.left.and.right.square"
        case .homeAssistant: "house"
        case .screenshots: "photo.on.rectangle.angled"
        case .aphrodite: "sparkles.rectangle.stack"
        case .codexUsage, .claudeUsage: nil
        }
    }

    /// Template brand logo from the asset catalog, used when the page has no SF Symbol.
    var tabImageName: String? {
        switch self {
        case .codexUsage: RemoteCodexUsagePresentation.tabImageName
        case .claudeUsage: RemoteClaudeUsagePresentation.tabImageName
        case .customize, .controls, .trackpad, .systemMonitor, .soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .aphrodite: nil
        }
    }

    var requiresPlus: Bool {
        switch self {
        case .soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .aphrodite: true
        case .customize, .controls, .trackpad, .systemMonitor, .codexUsage, .claudeUsage: false
        }
    }

    var isAlwaysVisible: Bool { self == .controls }
}
