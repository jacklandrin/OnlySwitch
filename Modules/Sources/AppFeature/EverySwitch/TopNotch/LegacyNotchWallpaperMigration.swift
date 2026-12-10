import Foundation
import OSLog
import Extensions

/// Earlier versions hid the notch by replacing the wallpaper with a copy that had a
/// black bar baked in. Restores the user's wallpaper on any screen still showing one.
struct LegacyNotchWallpaperMigration {
    let store: TopNotchWallpaperStore

    @discardableResult
    func run<Screen>(screens: [Screen], currentURL: (Screen) -> URL?, setURL: (URL, Screen) -> Bool) -> Bool {
        var found = false
        for screen in screens {
            guard let current = currentURL(screen), store.isProcessedWallpaper(current) else { continue }
            found = true
            let restored = store.restoreCandidates(for: current).first { setURL($0, screen) }
            if let restored {
                Logger.internalSwitch.info("restored legacy notch wallpaper to \(restored.path)")
            } else {
                Logger.internalSwitch.error("could not restore legacy notch wallpaper \(current.path)")
            }
        }
        return found
    }
}
