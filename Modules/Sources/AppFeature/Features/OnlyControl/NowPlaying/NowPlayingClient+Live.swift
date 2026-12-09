import AppKit
import OnlyControl

extension NowPlayingClient {
    static let appLive = Self(
        snapshot: { source in
            source.requiresAutomation ? NowPlayingMusicLive.snapshot(source) : NowPlayingLocalLive.snapshot(source)
        },
        perform: { command, source in
            if source.requiresAutomation {
                NowPlayingMusicLive.perform(command, source: source)
            } else {
                NowPlayingLocalLive.perform(command, source: source)
            }
        },
        requestAccess: { source in await NowPlayingMusicLive.requestAccess(source) },
        openApp: { source in NowPlayingMusicLive.openApp(source) },
        openAutomationSettings: {
            guard let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
            ) else { return }
            NSWorkspace.shared.open(url)
        }
    )
}
