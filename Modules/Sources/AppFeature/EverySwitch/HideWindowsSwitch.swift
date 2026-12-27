//
//  HideWindowsSwitch.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/12/20.
//

import Foundation
import AppKit
import Switches
import Defines

final class HideWindowsSwitch: SwitchProvider, @unchecked Sendable {
    var type: SwitchType = .hideWindows
    
    var delegate: SwitchDelegate?

    @MainActor
    func currentStatus() async -> Bool {
        return Preferences.shared.windowsHidden
    }

    @MainActor
    func currentInfo() async -> String {
        return ""
    }
    
    @MainActor
    func operateSwitch(isOn: Bool) async throws {
        if isOn {
            try saveSessionGlobal()
        } else {
            try await restoreSessionGlobal()
        }
    }
    
    func isVisible() -> Bool {
        return true
    }
    
    @MainActor
    private func saveSessionGlobal() throws {
        guard !Preferences.shared.windowsHidden else {return}
        var apps = [AppsSession]()
        // Read before anything changes which app is in front.
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let windowOwners = Self.windowOwnersFrontToBack()
        // Some windows can't be hidden unless the app is `.regular`. Leave that state afterwards:
        // a regular app's popover never shows over another app's full-screen Space.
        NSApp.setActivationPolicy(.regular)
        defer { NSApp.hideDockIcon() }
        let runningApps = Self.frontToBack(
            NSWorkspace.shared.runningApplications,
            processIdentifier: \.processIdentifier,
            frontmost: frontmost,
            windowOwners: windowOwners
        )
    
        for runningApp in runningApps {
            let session = AppsSession(appName: runningApp.localizedName!,
                                      appUrl: runningApp.executableURL!.absoluteString)
            if runningApp.activationPolicy == .regular &&
                session.appName != "Only Switch" {
                runningApp.hide()
                apps.append(session)
            }
            
        }
        
        if let data = try? JSONEncoder().encode(apps) {
            Preferences.shared.hiddenWindowsInfo = data
            Preferences.shared.windowsHidden = true
        }
    
    }
    
    /// Sorts apps by their frontmost window, the active app first. Apps without a visible window keep their order at the end.
    static func frontToBack<App>(
        _ apps: [App],
        processIdentifier: (App) -> pid_t,
        frontmost: pid_t?,
        windowOwners: [pid_t]
    ) -> [App] {
        var ranks = [pid_t: Int]()
        for pid in [frontmost].compactMap({ $0 }) + windowOwners where ranks[pid] == nil {
            ranks[pid] = ranks.count
        }
        return apps.enumerated()
            .sorted { lhs, rhs in
                let left = ranks[processIdentifier(lhs.element)] ?? .max
                let right = ranks[processIdentifier(rhs.element)] ?? .max
                return (left, lhs.offset) < (right, rhs.offset)
            }
            .map(\.element)
    }

    /// The owners of the normal-level windows on screen, front to back.
    private static func windowOwnersFrontToBack() -> [pid_t] {
        let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []
        return windows.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == 0 else { return nil }
            return window[kCGWindowOwnerPID as String] as? pid_t
        }
    }

    @MainActor
    private func restoreSessionGlobal() async throws {
        guard Preferences.shared.windowsHidden,
              let data = Preferences.shared.hiddenWindowsInfo else {return}
        
        if let apps = try? JSONDecoder().decode([AppsSession].self, from: data) {
            // Saved front to back. Each app shows in front of the ones already shown, so start from the back.
            var frontApp: NSRunningApplication?
            for appSession in apps.reversed() {
                frontApp = try await restore(name: appSession.appName, url: appSession.appUrl)
            }
            frontApp?.activate()
            Preferences.shared.windowsHidden = false
            Preferences.shared.hiddenWindowsInfo = nil
        }
        
    }
    
    /// Returns the app if it was still running.
    @MainActor
    private func restore(name: String, url: String) async throws -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.runningApplications.filter ({
            return $0.localizedName == name
        }).first else {
            do {
                let task = Process()
                task.executableURL = URL.init(string:url)
                try task.run()
            } catch {
                throw SwitchError.RestoreWindowsFailed
            }
            return nil
        }

        app.unhide()
        // Unhiding is asynchronous: without waiting, the apps show in an arbitrary order.
        // An app that doesn't answer must not hold up the others.
        for _ in 0..<25 where app.isHidden {
            try await Task.sleep(for: .milliseconds(20))
        }
        return app
    }
}

private struct AppsSession: Codable {
    let appName:String
    let appUrl:String
    
    enum CodingKeys:String, CodingKey {
        case appName
        case appUrl
    }
}

