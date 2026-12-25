//
//  KeyboardShortcutsDefine.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2023/10/27.
//

import Foundation
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let invokePopoverShortcutsName = Self("invokePopover")
    static let openScreenshotsTab = Self("openScreenshotsTab")
    static let askAboutScreen = Self("askAboutScreen")
    /// Set once, where the user has chosen none. One that was changed or cleared stays that way.
    static let talkAboutScreen = Self("talkAboutScreen", initial: .init(.s, modifiers: .control))
}
