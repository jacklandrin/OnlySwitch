import SwiftUI

/// What a paywall is selling: the whole subscription, or the Plus feature the user just tried to open.
enum RemotePlusFeature: Equatable, Sendable {
    case all
    case customizeControls
    case soundMixer
    case brightness
    case menuBarSpacing
    case homeAssistant
    case screenshots
    case aphrodite
    case trackpadGestures
    case skywalkMicrophone

    /// One line under the "OnlyRemote Plus" title.
    var subtitle: LocalizedStringKey {
        switch self {
        case .customizeControls: "Add up to 12 controls for free. Unlock unlimited controls with OnlyRemote Plus."
        case .all: "One subscription unlocks every OnlyRemote Plus feature."
        case .soundMixer: "Sound Mixer requires an active OnlyRemote Plus subscription."
        case .brightness: "Brightness requires an active OnlyRemote Plus subscription."
        case .menuBarSpacing: "Menu Bar Spacing requires an active OnlyRemote Plus subscription."
        case .homeAssistant: "Home Assistant requires an active OnlyRemote Plus subscription."
        case .screenshots: "Screenshots & Record requires an active OnlyRemote Plus subscription."
        case .aphrodite: "Aphrodite requires an active OnlyRemote Plus subscription."
        case .trackpadGestures: "Advanced trackpad gestures require an active OnlyRemote Plus subscription."
        case .skywalkMicrophone: "Skywalk Microphone requires an active OnlyRemote Plus subscription."
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .customizeControls: "Unlimited Customize Controls"
        case .all: "Everything in OnlyRemote Plus"
        case .soundMixer: "Sound Mixer"
        case .brightness: "Brightness"
        case .menuBarSpacing: "Menu Bar Spacing"
        case .homeAssistant: "Home Assistant"
        case .screenshots: "Screenshots & Record"
        case .aphrodite: "Aphrodite personal tools"
        case .trackpadGestures: "Advanced Trackpad Gestures"
        case .skywalkMicrophone: "Skywalk Microphone"
        }
    }

    var symbol: String {
        switch self {
        case .customizeControls: "square.grid.2x2"
        case .all: "sparkles"
        case .soundMixer: "slider.horizontal.3"
        case .brightness: "sun.max"
        case .menuBarSpacing: "arrow.left.and.right.square"
        case .homeAssistant: "house"
        case .screenshots: "photo.on.rectangle.angled"
        case .aphrodite: "wand.and.stars"
        case .trackpadGestures: "rectangle.and.hand.point.up.left"
        case .skywalkMicrophone: "mic.fill"
        }
    }

    var description: LocalizedStringKey {
        switch self {
        case .customizeControls:
            "Place more than 12 switches, buttons, sliders and status modules on each Mac’s Customize page."
        case .all:
            "Unlimited Customize controls, Sound Mixer, Brightness, Menu Bar Spacing, Home Assistant, Screenshots & Record, Aphrodite personal tools, advanced trackpad gestures and Skywalk Microphone."
        case .soundMixer:
            "Set the volume of each app on your Mac, choose output devices and apply equalizer presets."
        case .brightness:
            "Adjust the brightness of your Mac’s built-in and external displays."
        case .menuBarSpacing:
            "Set the space between your Mac’s menu bar icons."
        case .homeAssistant:
            "Control the Home Assistant devices you chose in OnlySwitch on your Mac."
        case .screenshots:
            "Browse your Mac’s screenshots and screen recordings, play recordings, and copy or delete them."
        case .aphrodite:
            "Sync personal tools from OnlySwitch on your Mac and use saved tools offline."
        case .trackpadGestures:
            "Pinch to zoom, drag windows with three fingers, and swipe with four fingers for Mission Control, App Exposé and Spaces."
        case .skywalkMicrophone:
            "Hold a button on your iPhone or iPad and speak to Skywalk on your Mac."
        }
    }

    /// The smaller line at the bottom of the feature card.
    var detail: LocalizedStringKey {
        switch self {
        case .all: "Control your Mac from your iPhone or iPad."
        case .aphrodite: "Create tools on your Mac. Run them on your iPhone or iPad."
        case .customizeControls, .soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .trackpadGestures, .skywalkMicrophone:
            "One subscription unlocks every OnlyRemote Plus feature."
        }
    }

    var detailSymbol: String {
        self == .aphrodite || self == .all ? "desktopcomputer.and.iphone" : "sparkles"
    }

    var activeMessage: LocalizedStringKey {
        switch self {
        case .aphrodite: "Active subscription found. Aphrodite is ready to use."
        case .all, .customizeControls, .soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .trackpadGestures, .skywalkMicrophone:
            "Active subscription found. OnlyRemote Plus is ready to use."
        }
    }
}
