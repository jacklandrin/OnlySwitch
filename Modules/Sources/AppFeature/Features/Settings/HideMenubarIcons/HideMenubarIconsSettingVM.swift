//
//  HideMenubarIconsSettingVM.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/6/8.
//

import AppKit
import ApplicationServices
import CoreGraphics
import Dependencies
import Foundation
import SwiftUI
import Combine

struct MenuBarIconSettingsClient: Sendable, DependencyKey {
    var style: @MainActor @Sendable () -> String
    var setStyle: @MainActor @Sendable (String) -> Void
    var liveIcons: @MainActor @Sendable () -> Bool
    var setLiveIcons: @MainActor @Sendable (Bool) -> Void
    var requestScreenRecording: @MainActor @Sendable () -> Bool
    var hasScreenRecording: @MainActor @Sendable () -> Bool
    var enablesAfterRelaunch: @MainActor @Sendable () -> Bool
    var setEnablesAfterRelaunch: @MainActor @Sendable (Bool) -> Void
    /// Returns false when the app could not relaunch and keeps running.
    var relaunch: @MainActor @Sendable () -> Bool

    static let liveValue = Self(
        style: { Preferences.shared.menuBarExpansionStyle },
        setStyle: { Preferences.shared.menuBarExpansionStyle = $0 },
        liveIcons: { Preferences.shared.showLiveMenuBarIcons },
        setLiveIcons: { Preferences.shared.showLiveMenuBarIcons = $0 },
        requestScreenRecording: { CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() },
        hasScreenRecording: { CGPreflightScreenCaptureAccess() },
        enablesAfterRelaunch: { Preferences.shared.enableLiveMenuBarIconsAfterRelaunch },
        setEnablesAfterRelaunch: { Preferences.shared.enableLiveMenuBarIconsAfterRelaunch = $0 },
        relaunch: { AppRelauncher.relaunch() }  // Refused while apps are being reopened.
    )

    static let testValue = Self(
        style: { "inline" }, setStyle: { _ in },
        liveIcons: { false }, setLiveIcons: { _ in },
        requestScreenRecording: { false },
        hasScreenRecording: { false },
        enablesAfterRelaunch: { false }, setEnablesAfterRelaunch: { _ in },
        relaunch: { false }
    )

    /// Turns original icons on if the last session quit to pick up the permission. One attempt only,
    /// so a permission granted much later for another feature does not turn them on.
    @MainActor func finishRelaunch() {
        guard enablesAfterRelaunch() else { return }
        setEnablesAfterRelaunch(false)
        if hasScreenRecording() { setLiveIcons(true) }
    }
}

@MainActor
class HideMenubarIconsSettingVM:ObservableObject {
    @Dependency(MenuBarIconSettingsClient.self) private var iconSettings
    private var cancellables = Set<AnyCancellable>()
    private var preferencesPublisher = PreferencesObserver.shared
    private let operatingSystemMajorVersion: @Sendable () -> Int
    @Published private var preferences = PreferencesObserver.shared.preferences
    private let requestAccessibility: @MainActor () -> Bool
    @Published private(set) var needsAccessibility = false
    @Published private(set) var needsScreenRecording = false
    private let permissionPane: AccessibilityPermissionPane
    private let openURL: @MainActor (URL) -> Void

    var permissionRequirementKey: String { permissionPane.requirementKey }
    var permissionRetryKey: String { permissionPane.retryKey }
    var secondRowExplanationKey: String { permissionPane.secondRowKey }

    func openPermissionSettings() {
        openURL(AccessibilityPermissionPane.settingsURL)
    }

    var supportsSecondRow: Bool { operatingSystemMajorVersion() >= 15 }

    var usesSecondRow: Bool {
        get {
            MenuBarExpansionStyle.resolve(
                iconSettings.style(), major: operatingSystemMajorVersion()
            ) == .secondRow
        }
        set {
            guard supportsSecondRow else { return }
            if newValue && !requestAccessibility() {
                needsAccessibility = true
                return
            }
            needsAccessibility = false
            needsScreenRecording = false
            iconSettings.setStyle((newValue ? MenuBarExpansionStyle.secondRow : .inline).rawValue)
        }
    }

    var showLiveMenuBarIcons: Bool {
        get { usesSecondRow && iconSettings.liveIcons() }
        set {
            guard usesSecondRow, newValue != iconSettings.liveIcons() else { return }
            if newValue && !iconSettings.requestScreenRecording() {
                needsScreenRecording = true
                return
            }
            needsScreenRecording = false
            iconSettings.setLiveIcons(newValue)
        }
    }

    /// macOS reports a new Screen Recording permission only to a new process.
    func relaunchForScreenRecording() {
        iconSettings.setEnablesAfterRelaunch(true)
        if !iconSettings.relaunch() { iconSettings.setEnablesAfterRelaunch(false) }
    }

    var durationSet = [0, 5, 10, 15, 30, 60]
    var showsNativeVisibilityLimitation: Bool {
        operatingSystemMajorVersion() >= 27
    }

    var isEnable:Bool {
        get {
            return preferences.menubarCollaspable
        }
        set {
            // Preferences is a class, so changing its property doesn't fire @Published.
            objectWillChange.send()
            preferences.menubarCollaspable = newValue
        }
    }
    
    var automaticallyHideTime:Int {
        get {
            return preferences.autoCollapseMenubarTime
        }
        set {
            // Preferences is a class, so changing its property doesn't fire @Published.
            objectWillChange.send()
            preferences.autoCollapseMenubarTime = newValue
        }
    }
    
    
    init(
        operatingSystemMajorVersion: @escaping @Sendable () -> Int = {
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        },
        requestAccessibility: @escaping @MainActor () -> Bool = {
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        },
        permissionPane: AccessibilityPermissionPane = .current,
        openURL: @escaping @MainActor (URL) -> Void = { _ = NSWorkspace.shared.open($0) }
    ) {
        self.permissionPane = permissionPane
        self.openURL = openURL
        self.requestAccessibility = requestAccessibility
        self.operatingSystemMajorVersion = operatingSystemMajorVersion
        preferencesPublisher.$preferences.sink{_ in
            self.objectWillChange.send()
        }.store(in: &cancellables)
    }
    
    func converTimeDescription(duration:Int) -> String {
        if duration == 0 {
            return "never".localized()
        } else if duration == 60 {
            return "1 minute".localized()
        } else {
            return "\(duration) " + "seconds".localized()
        }
    }
}
