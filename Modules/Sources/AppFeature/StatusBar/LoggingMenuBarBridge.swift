//
//  LoggingMenuBarBridge.swift
//  OnlySwitch
//

import Extensions
import Foundation
import OSLog

/// Records why the private menu bar API failed before the visibility applier replaces the error.
@MainActor
final class LoggingMenuBarBridge: PrivateMenuBarBridging {
    private let bridge: PrivateMenuBarBridging

    init(wrapping bridge: PrivateMenuBarBridging) {
        self.bridge = bridge
    }

    /// Read by the applier only when it is about to activate.
    var isAvailable: Bool {
        let isAvailable = bridge.isAvailable
        if !isAvailable {
            Logger.statusBar.warning("Private menu bar API is unavailable")
        }
        return isAvailable
    }

    func activate(allowedSystemItems: [Int], allowedBundleIdentifiers: [String]) async throws {
        do {
            try await bridge.activate(
                allowedSystemItems: allowedSystemItems,
                allowedBundleIdentifiers: allowedBundleIdentifiers
            )
        } catch {
            let underlying = error as NSError
            Logger.statusBar.warning(
                "Private menu bar activation failed: \(underlying.domain, privacy: .public) \(underlying.code, privacy: .public)"
            )
            throw error
        }
    }

    func invalidate() {
        bridge.invalidate()
    }
}
