import Foundation
import Testing
@testable import Extensions

struct SettingsBackupTests {
    private func makeDefaults() -> UserDefaults {
        let suite = "SettingsBackupTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func roundTripPreservesAllSections() throws {
        let orderDic = ["1": 3, "2": 1]
        let backup = SettingsBackup(
            preferences: [
                UserDefaults.Key.orderWeight: orderDic,
                UserDefaults.Key.menubarIcon: "menubar_2",
                "KeyboardShortcuts_invokePopover": "{\"carbonKeyCode\":1}",
            ],
            sharedPreferences: [UserDefaults.Key.AppLanguage: "tr"],
            radioStations: [RadioStationBackup(title: "Example FM", url: "https://example.com/stream")],
            evolution: EvolutionBackup(
                preExecution: "export PATH=/opt/homebrew/bin:$PATH",
                commands: [["id": UUID().uuidString, "name": "Say hi", "itemType": "Button", "singleCommand": "echo hi"]]
            )
        )

        let decoded = try SettingsBackup(data: try backup.encoded())

        #expect(decoded.preferences[UserDefaults.Key.orderWeight] as? [String: Int] == orderDic)
        #expect(decoded.preferences[UserDefaults.Key.menubarIcon] as? String == "menubar_2")
        #expect(decoded.preferences["KeyboardShortcuts_invokePopover"] as? String == "{\"carbonKeyCode\":1}")
        #expect(decoded.sharedPreferences[UserDefaults.Key.AppLanguage] as? String == "tr")
        #expect(decoded.radioStations == backup.radioStations)
        #expect(decoded.evolution == backup.evolution)
    }

    @Test func decodingDropsKeysOutsideTheAllowlist() throws {
        let root: [String: Any] = [
            "formatVersion": 1,
            "preferences": [
                UserDefaults.Key.claudeAPI: "sk-should-not-import",
                UserDefaults.Key.authenticatorAccounts: "secret",
                "NSSomeSystemKey": true,
                UserDefaults.Key.showAds: false,
            ],
            "sharedPreferences": [UserDefaults.Key.AppLanguage: "de", "unrelated": 1],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)

        let decoded = try SettingsBackup(data: data)

        #expect(Set(decoded.preferences.keys) == [UserDefaults.Key.showAds])
        #expect(Set(decoded.sharedPreferences.keys) == [UserDefaults.Key.AppLanguage])
    }

    @Test func evolutionCommandsKeepOnlyKnownFields() {
        let evolution = EvolutionBackup(preExecution: nil, commands: [["name": "x", "unexpected": "y"]])
        #expect(evolution.commands == [["name": "x"]])
        #expect(!evolution.isEmpty)
        #expect(EvolutionBackup(preExecution: "", commands: []).isEmpty)
    }

    @Test func collectReadsOnlyExportableKeys() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: UserDefaults.Key.showDesktopPet)
        defaults.set("secret", forKey: UserDefaults.Key.openAIAPI)
        defaults.set("{}", forKey: "KeyboardShortcuts_1")

        let collected = SettingsBackup.collectPreferences(from: defaults)

        #expect(collected[UserDefaults.Key.showDesktopPet] as? Bool == true)
        #expect(collected["KeyboardShortcuts_1"] as? String == "{}")
        #expect(collected[UserDefaults.Key.openAIAPI] == nil)
    }

    @Test func preservesLegacySwitchVisibilityMaskInBackups() throws {
        let legacyMask = "10"
        let backup = SettingsBackup(
            preferences: [UserDefaults.Key.SwitchState: legacyMask],
            sharedPreferences: [:],
            radioStations: [],
            evolution: .init(preExecution: nil, commands: [])
        )

        let decoded = try SettingsBackup(data: try backup.encoded())

        #expect(decoded.preferences[UserDefaults.Key.SwitchState] as? String == legacyMask)

        let defaults = makeDefaults()
        SettingsBackup.replace(
            decoded.preferences,
            in: defaults,
            isAllowed: SettingsBackup.isExportablePreference
        )
        #expect(defaults.string(forKey: UserDefaults.Key.SwitchState) == legacyMask)
    }

    @Test func preservesExtensibleSwitchVisibilityIdentifiersInBackups() throws {
        let identifiers = ["darkMode", "mute"]
        let backup = SettingsBackup(
            preferences: [UserDefaults.Key.SwitchState: identifiers],
            sharedPreferences: [:],
            radioStations: [],
            evolution: .init(preExecution: nil, commands: [])
        )

        let decoded = try SettingsBackup(data: try backup.encoded())

        #expect(decoded.preferences[UserDefaults.Key.SwitchState] as? [String] == identifiers)

        let defaults = makeDefaults()
        SettingsBackup.replace(
            decoded.preferences,
            in: defaults,
            isAllowed: SettingsBackup.isExportablePreference
        )
        #expect(defaults.stringArray(forKey: UserDefaults.Key.SwitchState) == identifiers)
    }

    @Test func replaceWritesValuesAndResetsMissingSettingsOnly() {
        let defaults = makeDefaults()
        defaults.set(0.9, forKey: UserDefaults.Key.nightShiftStrength)
        defaults.set("{}", forKey: "KeyboardShortcuts_old")
        defaults.set("keep-me", forKey: UserDefaults.Key.claudeAPI)

        SettingsBackup.replace(
            [UserDefaults.Key.orderWeight: ["5": 0], UserDefaults.Key.claudeAPI: "from-file"],
            in: defaults,
            isAllowed: SettingsBackup.isExportablePreference
        )

        #expect(defaults.dictionary(forKey: UserDefaults.Key.orderWeight) as? [String: Int] == ["5": 0])
        #expect(defaults.object(forKey: UserDefaults.Key.nightShiftStrength) == nil)
        #expect(defaults.object(forKey: "KeyboardShortcuts_old") == nil)
        #expect(defaults.string(forKey: UserDefaults.Key.claudeAPI) == "keep-me")
    }

    @Test func includesSettingsStoredOutsideTheRegistryNames() {
        #expect(SettingsBackup.isExportablePreference("NSStatusItem Preferred Position Item-0"))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.canPlayEffectSound))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.menubarIcon))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.KeepAwakeKey))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.autoStopKeepAwakeOnSleep))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.nightShiftStrength))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.SwitchState))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.orderWeight))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.shortcutsDic))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.systemMonitorPreferences))
        #expect(SettingsBackup.isExportablePreference(UserDefaults.Key.showSystemMonitorTab))
        #expect(!SettingsBackup.isExportablePreference("remoteAccess.isEnabled"))
    }

    @Test func brightnessPreferencesRoundTripWithoutLiveDisplayState() throws {
        let keys = ["showBrightnessTabKey", "smoothBrightnessTransitionsKey",
                    "combinedBrightnessDimmingKey", "allowZeroSoftwareBrightnessKey",
                    "syncExternalBrightnessKey", "controlWithBrightnessKeysKey"]
        let suite = "BrightnessBackupTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for key in keys { defaults.set(false, forKey: key) }
        defaults.set(0.1, forKey: "brightnessLiveDisplayLevel")
        let collected = SettingsBackup.collectPreferences(from: defaults)
        for key in keys { #expect(collected[key] as? Bool == false) }
        #expect(collected["brightnessLiveDisplayLevel"] == nil)
        let backup = SettingsBackup(preferences: collected, sharedPreferences: [:],
            radioStations: [], evolution: .init(preExecution: nil, commands: []))
        let decoded = try SettingsBackup(data: backup.encoded())
        for key in keys { #expect(decoded.preferences[key] as? Bool == false) }
    }

    /// The spacing belongs to one Mac: only the tab's visibility is part of a backup.
    @Test func menuBarSpacingTabIsExportedWithoutValueOrHistory() throws {
        let key = UserDefaults.Key.showMenuBarSpacingTab
        #expect(key == "showMenuBarSpacingTabKey")
        let source = makeDefaults()
        source.set(false, forKey: key)
        let perMacKeys = ["menuBarSpacingHistory", "NSStatusItemSpacing", "NSStatusItemSelectionPadding"]
        for key in perMacKeys { source.set(8, forKey: key) }
        let collected = SettingsBackup.collectPreferences(from: source)
        #expect(collected[key] as? Bool == false)
        for key in perMacKeys {
            #expect(collected[key] == nil, "\(key) is exported")
            #expect(SettingsBackup.isExportablePreference(key) == false, "\(key) can be imported")
        }
    }

    @Test func homeAssistantPreferencesAreExportedAndRoundTrip() throws {
        let values: [String: NSObject] = [
            UserDefaults.Key.homeAssistantServerURL: "https://ha.example:8123" as NSString,
            UserDefaults.Key.homeAssistantShowsHidden: true as NSNumber,
            UserDefaults.Key.homeAssistantSelectedEntities: ["light.desk", "switch.pump"] as NSArray,
            UserDefaults.Key.showHomeAssistantTab: false as NSNumber,
        ]
        // `@AppStorage` and stored backups depend on this name.
        #expect(UserDefaults.Key.showHomeAssistantTab == "showHomeAssistantTabKey")
        let source = makeDefaults()
        for (key, value) in values { source.set(value, forKey: key) }
        let backup = SettingsBackup(preferences: SettingsBackup.collectPreferences(from: source),
            sharedPreferences: [:], radioStations: [], evolution: .init(preExecution: nil, commands: []))
        let decoded = try SettingsBackup(data: backup.encoded())
        let destination = makeDefaults()
        SettingsBackup.replace(decoded.preferences, in: destination, isAllowed: SettingsBackup.isExportablePreference)
        for (key, value) in values {
            #expect(destination.object(forKey: key) as? NSObject == value, "\(key) is not restored")
        }
    }

    /// The access token is in the Keychain. A new Home Assistant key has to be added here on purpose.
    @Test func noOtherHomeAssistantKeyIsExported() {
        let exported = UserDefaults.Key.exportableKeys.filter { $0.localizedCaseInsensitiveContains("homeAssistant") }
        #expect(Set(exported) == [
            UserDefaults.Key.homeAssistantServerURL, UserDefaults.Key.homeAssistantShowsHidden,
            UserDefaults.Key.homeAssistantSelectedEntities, UserDefaults.Key.showHomeAssistantTab,
        ])
    }

    @Test func displayBrightnessMasterToggleIsExportedAndRoundTrips() throws {
        let key = UserDefaults.Key.displayBrightnessEnabled
        #expect(UserDefaults.Key.exportableKeys.contains(key))
        #expect(SettingsBackup.isExportablePreference(key))
        let source = makeDefaults()
        source.set(false, forKey: key)
        let collected = SettingsBackup.collectPreferences(from: source)
        #expect(collected[key] as? Bool == false)
        let backup = SettingsBackup(preferences: collected, sharedPreferences: [:],
            radioStations: [], evolution: .init(preExecution: nil, commands: []))
        let decoded = try SettingsBackup(data: backup.encoded())
        let destination = makeDefaults()
        SettingsBackup.replace(decoded.preferences, in: destination, isAllowed: SettingsBackup.isExportablePreference)
        #expect(!UserDefaults.isDisplayBrightnessEnabled(in: destination))
    }

    @Test func onlyControlLayoutIsExportedAndRoundTrips() throws {
        let key = UserDefaults.Key.onlyControlLayout
        #expect(UserDefaults.Key.exportableKeys.contains(key))
        #expect(SettingsBackup.isExportablePreference(key))
        // The legacy order weights stay exportable so older builds can still restore them.
        #expect(UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.onlyControlOrderWeight))
        let source = makeDefaults()
        let payload = Data(#"{"version":1,"entries":[{"id":"status.cpu","size":"wide"}],"removedIDs":[]}"#.utf8)
        source.set(payload, forKey: key)
        let collected = SettingsBackup.collectPreferences(from: source)
        let backup = SettingsBackup(preferences: collected, sharedPreferences: [:],
            radioStations: [], evolution: .init(preExecution: nil, commands: []))
        let decoded = try SettingsBackup(data: backup.encoded())
        let destination = makeDefaults()
        SettingsBackup.replace(decoded.preferences, in: destination, isAllowed: SettingsBackup.isExportablePreference)
        #expect(destination.data(forKey: key) == payload)
    }

    @Test func externalDisplayDDCToggleIsExportedAndRoundTrips() throws {
        let key = UserDefaults.Key.externalDisplayDDCEnabled
        #expect(UserDefaults.Key.exportableKeys.contains(key))
        #expect(SettingsBackup.isExportablePreference(key))

        let source = makeDefaults()
        source.set(true, forKey: key)
        let collected = SettingsBackup.collectPreferences(from: source)
        #expect(collected[key] as? Bool == true)

        let backup = SettingsBackup(preferences: collected, sharedPreferences: [:],
            radioStations: [], evolution: .init(preExecution: nil, commands: []))
        let decoded = try SettingsBackup(data: backup.encoded())
        #expect(decoded.preferences[key] as? Bool == true)

        let destination = makeDefaults()
        SettingsBackup.replace(decoded.preferences, in: destination, isAllowed: SettingsBackup.isExportablePreference)
        #expect(UserDefaults.isExternalDisplayDDCEnabled(in: destination))
    }

    @Test func rejectsGarbageAndNewerVersions() throws {
        #expect(throws: SettingsBackupError.invalidFile) {
            try SettingsBackup(data: Data("not a plist".utf8))
        }
        let newer = try PropertyListSerialization.data(fromPropertyList: ["formatVersion": 99], format: .xml, options: 0)
        #expect(throws: SettingsBackupError.unsupportedVersion(99)) {
            try SettingsBackup(data: newer)
        }
    }
}
