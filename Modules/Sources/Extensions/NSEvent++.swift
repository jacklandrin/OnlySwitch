//
//  NSEvent++.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/12/19.
//

import AppKit

public extension NSEvent {
    /// Where the press happened on screen, in AppKit coordinates, also for a global monitor's event.
    var screenLocation: CGPoint {
        cgEvent.map { CGPoint(x: $0.location.x, y: CGDisplayBounds(CGMainDisplayID()).maxY - $0.location.y) }
            ?? NSEvent.mouseLocation
    }

    var isRightClicked: Bool {
        type == .rightMouseDown || (type == .leftMouseDown && modifierFlags.contains(.control))
    }
}
