import Foundation

struct RemoteTabConfiguration: Equatable, Sendable {
    var showsCustomize = true
    var showsTrackpad = true
    var showsSystemMonitor = true
    var showsSoundMixer = true
    var showsBrightness = true
    var showsMenuBarSpacing = true
    var showsHomeAssistant = true
    var showsScreenshots = true
    var showsCodexUsage = true
    var showsClaudeUsage = true
    var showsAphrodite = true

    var visiblePages: [RemoteAppPage] { RemoteAppPage.allCases.filter(isVisible) }

    func isVisible(_ page: RemoteAppPage) -> Bool {
        switch page {
        case .customize: showsCustomize
        case .controls: true
        case .trackpad: showsTrackpad
        case .systemMonitor: showsSystemMonitor
        case .soundMixer: showsSoundMixer
        case .brightness: showsBrightness
        case .menuBarSpacing: showsMenuBarSpacing
        case .homeAssistant: showsHomeAssistant
        case .screenshots: showsScreenshots
        case .codexUsage: showsCodexUsage
        case .claudeUsage: showsClaudeUsage
        case .aphrodite: showsAphrodite
        }
    }

    mutating func setVisibility(_ isVisible: Bool, for page: RemoteAppPage) {
        switch page {
        case .customize: showsCustomize = isVisible
        case .controls: break
        case .trackpad: showsTrackpad = isVisible
        case .systemMonitor: showsSystemMonitor = isVisible
        case .soundMixer: showsSoundMixer = isVisible
        case .brightness: showsBrightness = isVisible
        case .menuBarSpacing: showsMenuBarSpacing = isVisible
        case .homeAssistant: showsHomeAssistant = isVisible
        case .screenshots: showsScreenshots = isVisible
        case .codexUsage: showsCodexUsage = isVisible
        case .claudeUsage: showsClaudeUsage = isVisible
        case .aphrodite: showsAphrodite = isVisible
        }
    }
}
