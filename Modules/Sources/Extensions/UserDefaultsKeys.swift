//
//  UserDefaultsKeys.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/6/7.
//

import Foundation

public extension UserDefaults {
    struct Key {
        //General
        public static let menubarIcon = "menubarIconKey"
        public static let appearanceColumnCount = "appearanceColumnCountKey"
        public static let showAds = "showAdsKey"
        public static let hideTopNotch = "hideTopNotchKey"
        /// Per-Mac state: Hide Notch turned the menu bar background off; deliberately not exported.
        public static let hideTopNotchRestoresMenuBarBackground = "hideTopNotchRestoresMenuBarBackgroundKey"
        public static let showDesktopPet = "showDesktopPetKey"
        public static let desktopPetClickAction = "desktopPetClickActionKey"
        public static let desktopPetHungerEnabled = "desktopPetHungerEnabledKey"
        /// Desktop pet game state (`lastFedAt`); deliberately not exported.
        public static let desktopPetNeeds = "desktopPetNeedsKey"
        /// Newly added Settings pages the user has opened; their sidebar "New" badge stays hidden.
        public static let seenNewSettingsItems = "seenNewSettingsItemsKey"
        public static let dockPreviewEnabled = "dockPreviewEnabledKey"
        //Screen Guide
        public static let screenGuideScope = "screenGuideScopeKey"
        public static let screenGuideSpeaksReplies = "screenGuideSpeaksRepliesKey"
        public static let screenGuideSwitchControl = "screenGuideSwitchControlKey"
        /// Opening and quitting apps by name.
        public static let screenGuideAppControl = "screenGuideAppControlKey"
        public static let screenGuideSpeechLocale = "screenGuideSpeechLocaleKey"
        /// The microphone that stays open; not exported, because turning it on shows an explanation first.
        public static let screenGuideOpenListening = "screenGuideOpenListeningKey"
        /// Operating apps; deliberately not exported, because turning it on shows an explanation first.
        public static let screenGuideAct = "screenGuideActKey"
        /// Ordinary steps without a confirmation; not exported for the same reason.
        public static let screenGuideActWithoutConfirming = "screenGuideActWithoutConfirmingKey"
        /// Which model operates apps. Backed up like the selected model; consent is not, so it is asked for again.
        public static let screenGuideActModel = "screenGuideActModelKey"
        public static let screenGuideMemory = "screenGuideMemoryKey"
        /// Handing tasks to a coding agent; not exported, because turning it on shows an explanation first.
        public static let screenGuideDelegate = "screenGuideDelegateKey"
        /// Destinations the user agreed to send screenshots to; deliberately not exported.
        public static let screenGuideConsent = "screenGuideConsentKey"
        //Evolution
        public static let evolutionIDs = "evolutionIDsKey"
        //PomodoroTimer
        public static let WorkDuration = "WorkDurationKey"
        public static let RestDuration = "RestDurationKey"
        public static let RestAlert = "RestAlertKey"
        public static let WorkAlert = "WorkAlertKey"
        public static let AllowNotificationAlert = "AllowNotificationAlertKey"
        public static let PTimerCycleCount = "PTimerLoopCountKey"
        //AirPods
        public static let AirPodsAddress = "AirPodsAddressKey"
        //Radio
        public static let soundWaveEffectDisplay = "soundWaveEffectDisplayKey"
        public static let volume = "volumeKey"
        public static let hasRunRadio = "hasRunRadioKey"
        public static let radioStation = "radioStationKey"
        public static let allowNotificationChangingStation = "allowNotificationChangingStationKey"
        public static let allowNotificationTrack = "allowNotificationTrack"
        public static let radioEnable = "radioEnable"
        //Hidden menubar
        public static let menuBarExpansionStyle = "menuBarExpansionStyleKey"
        // Local opt-in to icon capture. Never restore this from a settings backup.
        public static let showLiveMenuBarIcons = "showLiveMenuBarIconsKey"
        /// Set when the app relaunches to pick up Screen Recording; read once at the next launch.
        public static let enableLiveMenuBarIconsAfterRelaunch = "enableLiveMenuBarIconsAfterRelaunchKey"
        /// Local ordering of the second row, deliberately omitted from exported settings.
        public static let menuBarSecondRowOrder = "menuBarSecondRowOrderKey"
        public static let isMenubarCollapse = "isMenubarCollapseKey"
        public static let autoCollapseMenubarTime = "autoCollapseMenubarTimeKey"
        public static let menubarCollapsable = "menubarCollapsableKey"
        //Switch
        public static let didInstallTailscaleSwitch = "didInstallTailscaleSwitchKey"
        public static let SwitchState = "SwitchStateKey"
        public static let didInstallReverseScrollDirectionSwitch = "didInstallReverseScrollDirectionSwitchKey"
        public static let reverseScrollDirectionEnabled = "reverseScrollDirectionEnabledKey"
        public static let reverseScrollDirectionOriginalNaturalScrolling = "reverseScrollDirectionOriginalNaturalScrollingKey"
        //Shortcuts
        public static let shortcutsDic = "shortcutsDicKey"
        //Sort
        public static let orderWeight = "orderWeightKey"
        public static let onlyControlOrderWeight = "onlyControlOrderWeightKey"
        public static let onlyControlLayout = "onlyControlLayoutKey"
        //Sound Mixer
        public static let soundMixerEnabled = "soundMixerEnabledKey"
        // System Monitor
        public static let systemMonitorPreferences = "systemMonitorPreferencesKey"
        public static let showSystemMonitorTab = "showSystemMonitorTabKey"
        public static let didInstallSystemMonitorSwitch = "didInstallSystemMonitorSwitchKey"
        // Xcode Cleaner
        public static let showAppUninstallerTab = "showAppUninstallerTabKey"
        public static let didInstallAppUninstallerSwitch = "didInstallAppUninstallerSwitchKey"
        public static let showXcodeCleanerTab = "showXcodeCleanerTabKey"
        public static let didInstallXcodeCleanerSwitch = "didInstallXcodeCleanerSwitchKey"
        // Screenshots
        public static let showScreenshotsTab = "showScreenshotsTabKey"
        /// Whether the menu-bar host closes like other tabs (outside click, after copy/open/edit) on Screenshots & Record (issue #238).
        public static let screenshotsAutoCloseWindow = "screenshotsAutoCloseWindowKey"
        /// Machine specific (system screenshot settings takeover); intentionally not exportable.
        public static let screenshotsCaptureEnabled = "screenshotsCaptureEnabledKey"
        /// Machine specific backup of `com.apple.screencapture` values; intentionally not exportable.
        public static let screenshotsPreviousCaptureSettings = "screenshotsPreviousCaptureSettingsKey"
        /// Machine specific backup of the Simulator screenshot save location; intentionally not exportable.
        public static let screenshotsPreviousSimulatorLocation = "screenshotsPreviousSimulatorLocationKey"
        // Schedules
        /// The schedule list; intentionally not exportable (targets are machine specific).
        public static let schedules = "schedulesKey"
        public static let showSchedulesTab = "showSchedulesTabKey"
        // Browser
        /// Bookmarks and the selected bookmark as JSON (`BrowserStoredState`).
        public static let browserState = "browserStateKey"
        public static let showBrowserTab = "showBrowserTabKey"
        // Home Assistant
        /// The origin of the server. Its access token is in the Keychain and never in a preference.
        public static let homeAssistantServerURL = "homeAssistantServerURLKey"
        public static let homeAssistantShowsHidden = "homeAssistantShowsHiddenKey"
        /// The ids of the entities in the tab, as a sorted array of strings.
        public static let homeAssistantSelectedEntities = "homeAssistantSelectedEntitiesKey"
        public static let showHomeAssistantTab = "showHomeAssistantTabKey"
        // Tabs
        /// Comma-separated `SectionBar.Section` ids for the optional popover/Only Control tabs.
        public static let tabOrder = "tabOrderKey"
        //BackNoises
        public static let backNoisesTrack = "backNoisesTrackKey"
        public static let automaticallyStopPlayNoiseTime = "automaticallyStopPlayNoiseTimeKey"
        //Keep Awake
        public static let autoStopKeepAwakeMode = "autoStopKeepAwakeModeKey"
        public static let autoStopKeepAwakeTime = "autoStopKeepAwakeTimeKey"
        public static let autoStopKeepAwakeStartDate = "autoStopKeepAwakeStartDateKey"
        public static let autoStopKeepAwakeEndDate = "autoStopKeepAwakeEndDateKey"
        public static let autoStopKeepAwakeOnSleep = "autoStopKeepAwakeOnSleepKey"
        public static let KeepAwakeKey = "KeepAwakeKey"
        // Display Brightness
        /// Master switch for the whole brightness feature; default on.
        public static let displayBrightnessEnabled = "displayBrightnessEnabledKey"
        /// Allows DDC I/O with external displays (issue #232); default off.
        public static let externalDisplayDDCEnabled = "externalDisplayDDCEnabledKey"
        public static let showBrightnessTab = "showBrightnessTabKey"
        public static let showMenuBarSpacingTab = "showMenuBarSpacingTabKey"
        public static let smoothBrightnessTransitions = "smoothBrightnessTransitionsKey"
        public static let combinedBrightnessDimming = "combinedBrightnessDimmingKey"
        public static let controlWithBrightnessKeys = "controlWithBrightnessKeysKey"
        public static let allowZeroSoftwareBrightness = "allowZeroSoftwareBrightnessKey"
        //Dim Screen
        public static let autoDimScreenTime = "autoDimScreenTimeKey"
        public static let dimScreenPercent = "dimScreenPercentKey"
        public static let syncExternalBrightness = "syncExternalBrightnessKey"
        //Night Shift
        public static let nightShiftStrength = "nightShiftStrengthKey"
        public static let nightShiftStartDate = "nightShiftStartDateKey"
        public static let nightShiftEndDate = "nightShiftEndDateKey"
        public static let isNightShiftScheduleOn = "isNightShiftScheduleOnKey"
        //Hide Windows
        public static let windowsHidden = "windowsHiddenKey"
        public static let hiddenWindowsInfo = "hiddenWindowsInfoKey"
        //Sticker
        public static let sticker = "stickerKey"
        //OnlyAgent
        public static let showClaudeUsageTab = "showClaudeUsageTabKey"
        public static let didInstallClaudeUsageSwitch = "didInstallClaudeUsageSwitchKey"
        public static let showCodexUsageTab = "showCodexUsageTabKey"
        public static let didInstallCodexUsageSwitch = "didInstallCodexUsageSwitchKey"
        public static let showAphroditeTab = "showAphroditeTabKey"
        public static let didInstallAphroditeSwitch = "didInstallAphroditeSwitchKey"
        public static let currentAIModel = "currentAIModelKey"
        public static let ollamaUrl = "ollamaUrlKey"
        public static let ollamaModels = "ollamaModelsKey"
        public static let openAIAPI = "openAIAPIKey"
        public static let openAIHost = "openAIHostKey"
        public static let geminiAPI = "geminiAPIKey"
        public static let claudeAPI = "claudeAPIKey"
        //KeyLight
        public static let keyLightBrightness = "keyLightBrightnessKey"
        // Authenticator
        public static let authenticatorEnabled = "authenticatorEnabledKey"
        public static let authenticatorAccounts = "authenticatorAccountsKey"
        //others
        public static let newestVersion = "newestVersionKey"
        public static let lastPromptedUpdateBuild = "lastPromptedUpdateBuildKey"
        public static let lastPromptedUpdateDate = "lastPromptedUpdateDateKey"
        public static let systemLangPriority = "systemLangPriority"
        public static let NSVolume = "NSVolumeKey"
        public static let ASVolume = "ASVolumeKey"
        public static let MicVolume = "MicVolumeKey"
        public static let ScreenSaverInterval = "ScreenSaverIntervalKey"
        public static let AppLanguage = "app_lang"
        public static let checkUpdateOnLaunch = "checkUpdateOnLaunchKey"
        public static let hideMenuAfterRunning = "hideMenuAfterRunningKey"
        public static let canPlayEffectSound = "canPlayESKey"
        public static let onlySwitchLaunchCampaignAcknowledgedDate = "onlySwitchLaunchCampaignAcknowledgedDateKey"
        public static let onlyRemoteCampaignAcknowledgedVersion = "onlyRemoteCampaignAcknowledgedVersionKey"

        /// `UserDefaults.standard` keys included in a settings backup.
        /// Deliberately excludes: API keys and authenticator secrets (never leave the device),
        /// hardware identifiers (AirPodsAddress), and internal/runtime state that isn't a
        /// user-facing setting (hasRunRadio, radioStation, window session state, caches,
        /// version-check bookkeeping, live volume mirrors).
        public static let exportableKeys: [String] = [
            menubarIcon, appearanceColumnCount, showAds, hideTopNotch, showDesktopPet, desktopPetClickAction, desktopPetHungerEnabled,
            dockPreviewEnabled,
            screenGuideScope, screenGuideSpeaksReplies, screenGuideSwitchControl, screenGuideAppControl, screenGuideSpeechLocale,
            screenGuideActModel, screenGuideMemory,
            evolutionIDs,
            WorkDuration, RestDuration, RestAlert, WorkAlert, AllowNotificationAlert, PTimerCycleCount,
            soundWaveEffectDisplay, volume, allowNotificationChangingStation, allowNotificationTrack, radioEnable,
            isMenubarCollapse, autoCollapseMenubarTime, menubarCollapsable, menuBarExpansionStyle,
            SwitchState, reverseScrollDirectionEnabled,
            shortcutsDic,
            orderWeight, onlyControlOrderWeight, onlyControlLayout,
            soundMixerEnabled,
            systemMonitorPreferences, showSystemMonitorTab, showXcodeCleanerTab, showAppUninstallerTab, showScreenshotsTab, screenshotsAutoCloseWindow, showSchedulesTab, showBrowserTab, browserState, tabOrder,
            backNoisesTrack, automaticallyStopPlayNoiseTime,
            autoStopKeepAwakeMode, autoStopKeepAwakeTime, autoStopKeepAwakeStartDate, autoStopKeepAwakeEndDate, autoStopKeepAwakeOnSleep, KeepAwakeKey,
            autoDimScreenTime, dimScreenPercent, syncExternalBrightness,
            displayBrightnessEnabled, externalDisplayDDCEnabled, showBrightnessTab, showMenuBarSpacingTab, smoothBrightnessTransitions, combinedBrightnessDimming, allowZeroSoftwareBrightness, controlWithBrightnessKeys,
            nightShiftStrength, nightShiftStartDate, nightShiftEndDate, isNightShiftScheduleOn,
            sticker,
            showCodexUsageTab, showClaudeUsageTab, showAphroditeTab, currentAIModel, ollamaUrl, openAIHost,
            keyLightBrightness,
            authenticatorEnabled,
            homeAssistantServerURL, homeAssistantShowsHidden, homeAssistantSelectedEntities, showHomeAssistantTab,
            ScreenSaverInterval, checkUpdateOnLaunch, hideMenuAfterRunning, canPlayEffectSound,
        ]

        /// Keys stored in the shared app-group suite (`<TeamPrefix>OnlySwitch.shared`), not in `.standard`.
        public static let sharedExportableKeys: [String] = [AppLanguage, systemLangPriority]
    }
}
