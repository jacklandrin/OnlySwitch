//
//  SettingsSearchKeywords.swift
//  OnlySwitch
//

import RemoteCore
import Switches
import Tailscale

/// The names of the settings on each page, as localization keys, for the sidebar search.
/// Update a page's list when its view gains, loses or renames a setting. Don't index user data.
extension SettingsItem {
    /// `barInfo()` also looks up images, so the titles are read only once.
    private static let builtInSwitchTitleKeys = SwitchType.offeredCases.map { $0.barInfo().title }

    var searchKeywordKeys: [String] {
        switch self {
        case .General:
            [
                "Launch at login", "Show Desktop Pet", "Sound Wave Effect", "Language:", "Appearance:",
            ] + SwitchListAppearance.allCases.map(\.rawValue) + [
                "Menu", "Show More Apps", "Hide Menu after Running", "Menu Bar Icon", "Show List",
                "Updates", "Check For Update...", "Check Updates on Launch", "Cache", "Clear Cache",
                "Backup", "Export Settings", "Import Settings", "About", "Send Email to Jacklandrin",
                "Quit Only Switch",
            ]
        case .Customize:
            BuiltInSwitchSection.allCases.filter { $0 != .other }.map(\.titleKey)
                + Self.builtInSwitchTitleKeys
        case .Tabs:
            ["Visible Tabs", "Reorder"] + SectionBar.Section.manageable.map(\.titleKey)
        case .DesktopPet:
            [
                "Desktop Pet Appearance", "Desktop Pet Create With AI", "Desktop Pet Click Action",
                "Desktop Pet Show OnlyControl", "Desktop Pet Run Control", "Desktop Pet Control",
                "Desktop Pet Gets Hungry",
            ]
        case .ScreenGuide:
            [
                "Screen Guide Shortcut", "Screen Guide Capture", "Screen Guide Talk Shortcut",
                "Screen Guide Speech Language", "Screen Guide Speak Replies", "Screen Guide Switch Control",
                "Screen Guide App Control", "Screen Guide Act", "Screen Guide Act Unattended",
                "Screen Guide Act Model", "Screen Guide Model", "Screen Guide Reset Consent",
                "Screen Guide Permissions", "Screen Guide Screen Recording", "Screen Guide Accessibility",
                "Screen Guide Microphone", "Screen Guide Memory", "Screen Guide Memory Use", "Screen Guide Open Listening", "Screen Guide Delegate",
            ]
        case .Shortcuts:
            ["My Shortcuts", "Gallery"]
        case .Evolution:
            ["My Evolutions", "Gallery", "Create with Only Agent", "Pre-execution"]
        case .Schedules:
            [
                "Schedule New", "Schedule Run Now", "Schedule Notification", "Schedule Target",
                "Schedule Action", "Schedule Repeat Interval", "Schedule Every Hour", "Schedule Day Of Week",
            ]
        case .Browser:
            [
                "Browser Page Size", "Browser Bookmarks", "Browser Add Bookmark", "Browser Website Data",
                "Browser Clear Website Data",
            ]
        case .HomeAssistant:
            ["Home Assistant Address", "Access Token", "Show hidden and diagnostic entities", "Remove Server"]
        case .ModelProviders:
            [
                "Ollama", "Open AI", "Codex", "Gemini", "Claude", "API Key:", "API Host:", "Models:",
                "Authorization:", "Sign In With ChatGPT",
            ]
        case .Aphrodite:
            ["Create a mini app", "Saved mini apps", "Import mini app", "Provider", "Model"]
        case .AirPods:
            []
        case .Radio:
            [
                "Allow Notification:", "Changing Station", "Soundtrack", "Volume", "Radio Favorites",
                "Radio Browse", "Radio Popular", "Radio Top Voted", "Radio Country", "Radio Tag",
                "Radio Add Manually", "Radio Import", "Radio Export",
            ]
        case .Authenticator:
            ["Import"]
        case .SystemMonitor:
            ["Compact mode", "Dashboard", "Menu Bar Indicators"]
                + SystemMonitorMetric.allCases.map(\.displayTitleKey)
        case .XcodeCleaner:
            [
                "Xcode Cleaner Known Storage", "Xcode Cleaner Scan", "Xcode Cleaner Caches",
                "Xcode Cleaner Derived Data", "Xcode Cleaner Xcode Caches", "Xcode Cleaner SPM Caches",
                "Xcode Cleaner Simulator Caches", "Xcode Cleaner Simulator Logs",
                "Xcode Cleaner Device Support", "Xcode Cleaner Devices", "Xcode Cleaner Runtimes",
            ]
        case .AppUninstaller:
            ["App Uninstaller Choose App", "App Uninstaller Drop Title", "App Uninstaller Open Privacy Settings"]
        case .Screenshots:
            [
                "Open Screenshots Tab", "Collect System Screenshots", "Screenshots Folder", "Show in Finder",
                "Window Behavior", "Keep Window Open", "Close Window Automatically",
            ]
        case .Tailscale:
            [
                "Tailscale Accounts", "Tailscale Add Account", "Tailscale Tailnet", "Tailscale Connection",
                "Tailscale Network Settings",
            ] + TailscalePreference.allCases.map(\.localizationKey)
        case .PomodoroTimer:
            [
                "Timer", "Work:", "Break:", "Cycle Count:", "Alerts", "Allow notification alert",
                "Turn on sound alert", "Work Alert:", "Break Alert:",
            ]
        case .HideMenubarIcons:
            [
                "Show hidden icons in a second row", "Use original menu bar icons",
                "Automatically hide icons after:", "Menu Bar Spacing",
            ]
        case .BackNoises:
            ["Volume", "Stop After:"]
        case .KeepAwake:
            [
                "Duration", "Keep Awake Until After:", "Schedule", "Daily Schedule:", "Turn off after sleep",
            ]
        case .DimScreen:
            [
                "Display Brightness", "Control External Displays via DDC", "Dim Screen", "Dim Brightness To",
                "Dim Screen After:", "Brightness", "Enable smooth brightness transitions",
                "Combine hardware and software dimming", "Sync brightness from built-in and Apple displays",
                "Allow zero software brightness", "Use keyboard brightness keys",
                "Match external displays to built-in", "Reset software dimming",
            ]
        case .NightShift:
            ["Strength", "Night Shift Strength", "Schedule", "Daily Schedule:"]
        case .KeyLight:
            ["Keyboard", "Brightness:", "Adjust keyboard brightness in low light"]
        case .PrivilegedAccess:
            [
                "Install & Authorize", "Repair Privileged Access", "Open System Settings",
                "Remove Privileged Access",
            ]
        case .iOSRemote:
            [
                "OnlyRemote for iPhone and iPad", "Download OnlyRemote on the App Store", "Remote Access",
                "Enable Remote Access", "Display Name", "Connected Devices", "Pairing", "Pairing Code",
                "Start Pairing", "Paired Devices",
            ]
        case .About:
            ["Version History:", "Privacy Policy", "Donation", "Join:"]
        }
    }
}
