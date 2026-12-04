import AppKit
import CoreFoundation
import Extensions
import Switches

@MainActor
enum ExternalSwitchStatus {
    static func read(_ type: SwitchType) async -> Bool? {
        let provider = type.getNewSwitchInstance()
        guard provider.isVisible(), type.barInfo().controlType != .Button else { return nil }

        switch type {
        case .darkMode:
            // Reads the running app's system appearance without requesting Automation access.
            return NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]).map { $0 == .darkAqua }
        case .hiddeDesktop:
            let domain = "com.apple.finder" as CFString
            guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
                return nil
            }
            let value = CFPreferencesCopyValue("CreateDesktop" as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            guard let value else { return false } // Finder shows desktop icons by default.
            if let number = value as? NSNumber { return !number.boolValue }
            switch value as? String {
            case "0": return true
            case "1": return false
            default: return nil
            }
        case .autohideDock:
            return await readSystemEventsBool(AutohideDockCMD.status)
        case .autohideMenuBar:
            return await readSystemEventsBool(AutoHideMenuBarCMD.status)
        case .screenSaver:
            guard let value = await readSystemEvents(ScreenSaverCMD.status), let interval = Int(value) else { return nil }
            return interval != 0
        default:
            return await provider.currentStatus()
        }
    }
    private static func readSystemEventsBool(_ command: String) async -> Bool? {
        switch await readSystemEvents(command) {
        case "true": true
        case "false": false
        default: nil
        }
    }

    private static func readSystemEvents(_ command: String) async -> String? {
        guard let application = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.systemevents"
        ).first else { return nil }
        let target = NSAppleEventDescriptor(processIdentifier: application.processIdentifier)
        guard AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, false) == noErr else {
            return nil
        }
        return try? await command.runAppleScript()
    }

}
