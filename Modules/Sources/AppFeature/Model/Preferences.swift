//
//  Preference.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/6/7.
//

import Foundation
import SwiftUI
import Switches
import SystemMonitor

final class Preferences: @unchecked Sendable {
    static let shared = Preferences()

    private init() {}

    // MARK: - System Monitor

    /// Monitor configuration is stored separately from live samples. The envelope makes
    /// future preference migrations explicit and lets malformed values self-heal.
    var systemMonitorPreferences: SystemMonitorPreferences {
        get {
            let defaults = UserDefaults.standard
            guard
                let data = defaults.data(forKey: UserDefaults.Key.systemMonitorPreferences),
                let stored = try? JSONDecoder().decode(StoredSystemMonitorPreferences.self, from: data),
                stored.version == StoredSystemMonitorPreferences.currentVersion,
                stored.historyPointCount == SystemMonitorHistory.maximumSampleCount
            else {
                let preferences = SystemMonitorPreferences()
                storeSystemMonitorPreferences(preferences, in: defaults)
                return preferences
            }

            let repaired = SystemMonitorPreferences(
                enabledPanelMetrics: stored.preferences.enabledPanelMetrics,
                menuBarMetrics: stored.preferences.menuBarMetrics,
                refreshInterval: stored.preferences.refreshInterval,
                isCompactMode: stored.preferences.isCompactMode
            )
            if repaired != stored.preferences {
                storeSystemMonitorPreferences(repaired, in: defaults)
            }
            return repaired
        }
        set {
            let repaired = SystemMonitorPreferences(
                enabledPanelMetrics: newValue.enabledPanelMetrics,
                menuBarMetrics: newValue.menuBarMetrics,
                refreshInterval: newValue.refreshInterval,
                isCompactMode: newValue.isCompactMode
            )
            storeSystemMonitorPreferences(repaired, in: .standard)
            NotificationCenter.default.post(name: .systemMonitorPreferencesChanged, object: repaired)
        }
    }

    private func storeSystemMonitorPreferences(_ preferences: SystemMonitorPreferences, in defaults: UserDefaults) {
        let stored = StoredSystemMonitorPreferences(preferences: preferences)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: UserDefaults.Key.systemMonitorPreferences)
    }

    // MARK: - Pomodoro Timer
    @UserDefaultValue(key: UserDefaults.Key.WorkDuration, defaultValue: 25 * 60)
    var workDuration:Int
    {
        didSet {
            NotificationCenter.default.post(name: .changePTDuration, object: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: SwitchType.pomodoroTimer)
            }
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.RestDuration, defaultValue: 5 * 60)
    var restDuration:Int {
        didSet {
            NotificationCenter.default.post(name: .changePTDuration, object: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: SwitchType.pomodoroTimer)
            }
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.RestAlert, defaultValue: EffectSound.alertBells.rawValue)
    var restAlert:String

    @UserDefaultValue(key: UserDefaults.Key.WorkAlert, defaultValue: EffectSound.bellNotification.rawValue)
    var workAlert:String

    @UserDefaultValue(key: UserDefaults.Key.AllowNotificationAlert, defaultValue: true)
    var allowNotificationAlert:Bool

    @UserDefaultValue(key: UserDefaults.Key.PTimerCycleCount, defaultValue: 1)
    var cycleCount:Int

    // MARK: - AirPods
    @UserDefaultValue(key: UserDefaults.Key.AirPodsAddress, defaultValue: nil)
    var airPodsAddress:String?

    // MARK: - Radio
    @UserDefaultValue(key: UserDefaults.Key.volume, defaultValue: 1.0)
    var volume:Float
    {
        didSet {
            let userInfo = [ "newValue" : volume ]
            NotificationCenter.default.post(name: .volumeChange, object: nil, userInfo: userInfo)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.soundWaveEffectDisplay, defaultValue: true)
    var soundWaveEffectDisplay:Bool{
        didSet {
            NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: SwitchType.radioStation)
            NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: SwitchType.backNoises)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.allowNotificationChangingStation, defaultValue: false)
    var allNotificationChangingStation:Bool

    @UserDefaultValue(key: UserDefaults.Key.allowNotificationTrack, defaultValue: false)
    var allNotificationTrack:Bool

    @UserDefaultValue(key: UserDefaults.Key.radioEnable, defaultValue: true)
    var radioEnable:Bool {
        didSet {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                NotificationCenter.default.post(name: .changeSettings, object: nil)
            }
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.radioStation, defaultValue: nil)
    var radioStationID:String?

    // MARK: - Shortcuts
    @UserDefaultValue(key: UserDefaults.Key.shortcutsDic, defaultValue: nil)
    var shortcutsDic:[String:Bool]?

    // MARK: - General
    @UserDefaultValue(key: UserDefaults.Key.menubarIcon, defaultValue: "menubar_0")
    var currentMenubarIcon:String
    {
        didSet {
            NotificationCenter.default.post(name: .changeMenuBarIcon, object: currentMenubarIcon)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.appearanceColumnCount, defaultValue: SwitchListAppearance.single.rawValue)
    var currentAppearance:String {
        didSet {
            NotificationCenter.default.post(name: .changeSettings, object: nil)
            NotificationCenter.default.post(name: .shouldHidePopover, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.showAds, defaultValue: true)
    var showAds:Bool {
        didSet {
            NotificationCenter.default.post(name: .changeSettings, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.hideTopNotch, defaultValue: false)
    var hideTopNotch: Bool

    @UserDefaultValue(key: UserDefaults.Key.showDesktopPet, defaultValue: false)
    var showDesktopPet: Bool {
        didSet {
            NotificationCenter.default.post(
                name: .desktopPetVisibilityChanged,
                object: showDesktopPet
            )
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.dockPreviewEnabled, defaultValue: false)
    var dockPreviewEnabled: Bool {
        didSet {
            NotificationCenter.default.post(
                name: .dockPreviewVisibilityChanged,
                object: dockPreviewEnabled
            )
        }
    }

    // MARK: - Hidden Menubar
    @UserDefaultValue(key: UserDefaults.Key.menuBarExpansionStyle, defaultValue: "inline")
    var menuBarExpansionStyle: String {
        didSet {
            NotificationCenter.default.post(name: .menuBarExpansionStyleChanged, object: nil)
        }
    }

    var resolvedMenuBarStyle: MenuBarExpansionStyle {
        .resolve(menuBarExpansionStyle, major: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    @UserDefaultValue(key: UserDefaults.Key.menuBarSecondRowOrder, defaultValue: [])
    var menuBarSecondRowOrder: [MenuBarLayoutID]

    @UserDefaultValue(key: UserDefaults.Key.showLiveMenuBarIcons, defaultValue: false)
    var showLiveMenuBarIcons: Bool {
        didSet {
            NotificationCenter.default.post(name: .liveMenuBarIconsChanged, object: showLiveMenuBarIcons)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.menubarCollapsable, defaultValue: true)
    var menubarCollaspable:Bool {
        didSet {
            NotificationCenter.default.post(name: .menubarCollapsable, object: menubarCollaspable)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                NotificationCenter.default.post(name: .changeSettings, object: nil)
            }
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.autoCollapseMenubarTime, defaultValue: 0)
    var autoCollapseMenubarTime:Int {
        didSet {
            NotificationCenter.default.post(name: .changeAutoMenubarCollapseTime, object: autoCollapseMenubarTime)
        }
    }

    var isAutoCollapseMenubar:Bool {
        autoCollapseMenubarTime != 0
    }

    // MARK: - BackNoises
    @UserDefaultValue(key: UserDefaults.Key.backNoisesTrack, defaultValue: "White Noises")
    var backNoisesTrack:String

    @UserDefaultValue(key: UserDefaults.Key.automaticallyStopPlayNoiseTime, defaultValue: 0)
    var automaticallyStopPlayNoiseTime:Int {
        didSet {
            NotificationCenter.default.post(name: .changeAutoStopNoiseTime, object: nil)
        }
    }

    var isAutoStopNoise:Bool {
        automaticallyStopPlayNoiseTime != 0
    }

    @UserDefaultValue(key: UserDefaults.Key.autoStopKeepAwakeMode, defaultValue: 1)
    var autoStopKeepAwakeMode:Int
    {
        didSet {
            NotificationCenter.default.post(name: .changeKeepAwakeSetting, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.autoStopKeepAwakeTime, defaultValue: 0)
    var autoStopKeepAwakeTime:Int
    {
        didSet {
            NotificationCenter.default.post(name: .changeKeepAwakeSetting, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.autoStopKeepAwakeStartDate, defaultValue: 0.0)
    var autoStopKeepAwakeStartDate:Double
    {
        didSet {
            NotificationCenter.default.post(name: .changeKeepAwakeSetting, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.autoStopKeepAwakeEndDate, defaultValue: 0.0)
    var autoStopKeepAwakeEndDate:Double
    {
        didSet {
            NotificationCenter.default.post(name: .changeKeepAwakeSetting, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.autoStopKeepAwakeOnSleep, defaultValue: false)
    var autoStopKeepAwakeOnSleep:Bool
    {
        didSet {
            NotificationCenter.default.post(name: .changeKeepAwakeSetting, object: nil)
        }
    }

    // MARK: - Dim Screen

    @UserDefaultValue(key: UserDefaults.Key.autoDimScreenTime, defaultValue: 0)
    var autoDimScreenTime:Int {
        didSet {
            NotificationCenter.default.post(name: .changeDimScreenSetting, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.dimScreenPercent, defaultValue: 0.5)
    var dimScreenPercent:Float {
        didSet {
            NotificationCenter.default.post(name: .changeDimScreenSetting, object: nil)
        }
    }

    /// When on, external monitors follow the built-in display's brightness
    /// (F1/F2, Control Center, Dim Screen, …) over DDC/CI.
    @UserDefaultValue(key: UserDefaults.Key.syncExternalBrightness, defaultValue: false)
    var syncExternalBrightness:Bool {
        didSet {
            NotificationCenter.default.post(name: .changeSyncExternalBrightnessSetting, object: nil)
        }
    }

    // MARK: - Night Shift
    @UserDefaultValue(key: UserDefaults.Key.nightShiftStrength, defaultValue: 0.5)
    var nightShiftStrength: Float {
        didSet {
            NotificationCenter.default.post(name: .changeNightShiftSetting, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.nightShiftStartDate, defaultValue: 0.0)
    var nightShiftStartDate: Double {
        didSet {
            NotificationCenter.default.post(name: .changeNightShiftSetting, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.nightShiftEndDate, defaultValue: 0.0)
    var nightShiftEndDate: Double {
        didSet {
            NotificationCenter.default.post(name: .changeNightShiftSetting, object: nil)
        }
    }

    @UserDefaultValue(key: UserDefaults.Key.isNightShiftScheduleOn, defaultValue: false)
    var isNightShiftScheduleOn: Bool {
        didSet {
            NotificationCenter.default.post(name: .changeNightShiftSetting, object: nil)
        }
    }

    //Hide Windows
    @UserDefaultValue(key: UserDefaults.Key.windowsHidden, defaultValue: false)
    var windowsHidden:Bool

    @UserDefaultValue(key: UserDefaults.Key.hiddenWindowsInfo, defaultValue: nil)
    var hiddenWindowsInfo:Data?

    //Sticker
    @UserDefaultValue(key: UserDefaults.Key.sticker, defaultValue: nil)
    var stickerData: Data?

    // KeyLight
    @UserDefaultValue(key: UserDefaults.Key.keyLightBrightness, defaultValue: 1.0)
    var keyLightBrightness: Float

    @UserDefaultValue(key: UserDefaults.Key.checkUpdateOnLaunch, defaultValue: true)
    var checkUpdateOnLaunch: Bool
}
