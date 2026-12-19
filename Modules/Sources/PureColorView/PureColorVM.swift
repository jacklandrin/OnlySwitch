//
//  PureColorVM.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/5/22.
//

import SwiftUI
import CoreGraphics

@MainActor
class PureColorVM:ObservableObject {
    private let exitScreenTestModeAction: @MainActor () -> Void
    
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    
    private var isLeftArrowPressed = false
    {
        didSet {
            if isLeftArrowPressed {
                if colorIndex > 0 {
                    colorIndex -= 1
                } else {
                    colorIndex = colorList.count - 1
                }
                withAnimation{
                    currentColor = colorList[colorIndex]
                }
            }
        }
    }
    
    private var isRightArrowPressed = false
    {
        didSet {
            if isRightArrowPressed {
                if colorIndex < colorList.count - 1 {
                    colorIndex += 1
                } else {
                    colorIndex = 0
                }
                withAnimation{
                    currentColor = colorList[colorIndex]
                }
            }
        }
    }
    
    private var colorList:[Color] = [.black, .white, .red, .green, .blue]
    private var colorIndex:Int = 0
    @Published var currentColor: Color = .black
    @Published var tipAlpha = 1.0
    
    init(exitScreenTestMode: @escaping @MainActor () -> Void = {}) {
        self.exitScreenTestModeAction = exitScreenTestMode
    }
    
    var isHovering:Bool = false
    {
        didSet {
            tipAlpha = isHovering ? 1.0 : 0.0
        }
    }
    
    func pressLeftButton() {
        if colorIndex > 0 {
            colorIndex -= 1
        } else {
            colorIndex = colorList.count - 1
        }
        withAnimation{
            currentColor = colorList[colorIndex]
        }
    }
    
    func pressRightButton() {
        if colorIndex < colorList.count - 1 {
            colorIndex += 1
        } else {
            colorIndex = 0
        }
        withAnimation{
            currentColor = colorList[colorIndex]
        }
    }
    
    func exitScreenTestMode() {
        exitScreenTestModeAction()
    }
    
    
    func lockKeyboard() -> Bool {
        guard eventTap == nil else { return true }
        let eventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << 14) // power button

        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: { _, _, _, _ in nil },
            userInfo: nil
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func unlockKeyboard() {
        guard let eventTap else { return }
        CGEvent.tapEnable(tap: eventTap, enable: false)
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            CFRunLoopSourceInvalidate(runLoopSource)
        }
        CFMachPortInvalidate(eventTap)
        self.runLoopSource = nil
        self.eventTap = nil
    }
}
