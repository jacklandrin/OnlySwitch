import CoreBluetooth
import Defines
import Extensions
import Foundation
import OSLog
import ScreenGuide
import Switches

/// The only switches a model may propose. Adding one here is a security decision: see ARCHITECTURE.md, "Screen Guide".
enum ScreenGuideSwitchCatalog {
    /// The English name the model sees, where the title alone is ambiguous.
    static let allowed: [(type: SwitchType, modelName: String)] = [
        (.darkMode, "Dark Mode"),
        (.nightShift, "Night Shift"),
        (.trueTone, "True Tone"),
        (.keepAwake, "Keep Awake (prevents display sleep)"),
        (.lowpowerMode, "Low Power Mode"),
        (.mute, "Mute sound output"),
        (.bluetooth, "Bluetooth"),
        (.keyLight, "Keyboard backlight"),
        (.fkey, "Use F1, F2, etc. as standard function keys"),
        (.reverseScrollDirection, "Natural Scrolling (on reverses the mouse wheel's direction)"),
        (.hiddeDesktop, "Hide desktop icons"),
        (.topNotch, "Hide the display notch"),
        (.autohideDock, "Automatically hide the Dock"),
        (.autohideMenuBar, "Automatically hide the menu bar"),
        (.hideMenubarIcons, "Hide menu bar icons"),
        (.dockRecent, "Show recent apps in the Dock"),
        (.dockPreview, "Dock window previews"),
        (.hiddenFiles, "Show hidden files in Finder"),
        (.showExtensionName, "Show file name extensions"),
        (.showFinderPathbar, "Show the Finder path bar"),
        (.showUserLibrary, "Show the user Library folder"),
        (.pomodoroTimer, "Pomodoro timer"),
        (.topSticker, "Sticky notes on top of other windows"),
        (.desktopPet, "Desktop pet"),
    ]

    /// These read as off when Automation access is missing, or, for recent apps, when the setting was never written.
    static let unreliableOffReadings: Set<SwitchType> = [.darkMode, .autohideDock, .autohideMenuBar, .dockRecent]

    /// The others are always visible. Creating a switch only to ask would start its timers, and can resume Keep Awake.
    static let visibilityDependsOnMac: Set<SwitchType> = [.nightShift, .trueTone, .fkey, .topNotch, .hideMenubarIcons]

    static func type(for id: String) -> SwitchType? {
        allowed.first { $0.type.rawValue == id }?.type
    }

    static func outcome(for error: any Error) -> ScreenGuideActionOutcome {
        switch error as? PrivilegedOperationClientError {
        case .notInstalled, .requiresApproval, .disabled, .unavailable: .needsSetup
        default: .failed
        }
    }
}

extension ScreenGuideSwitchClient {
    static let app = Self.live(
        // The registered instance is the one the switch list shows.
        makeSwitch: { SwitchManager.shared.getSwitch(of: $0) ?? $0.getNewSwitchInstance() },
        clock: ContinuousClock()
    )

    @MainActor private static func describe(_ type: SwitchType, _ modelName: String) -> ScreenGuideSwitch {
        ScreenGuideSwitch(
            id: type.rawValue, modelName: modelName, title: type.barInfo().title.localized(),
            offWarningKey: type == .bluetooth ? "Screen Guide Plan Bluetooth Warning" : nil
        )
    }

    static func live(
        makeSwitch: @escaping @MainActor @Sendable (SwitchType) -> any SwitchProvider, clock: any Clock<Duration>,
        bluetoothIsReadable: @escaping @MainActor @Sendable () -> Bool = {
            [.poweredOn, .poweredOff].contains(BluetoothDevicesManager.shared.centralManager.state)
        }
    ) -> Self {
        Self(
            offered: {
                await MainActor.run {
                    ScreenGuideSwitchCatalog.allowed.compactMap { type, modelName in
                        guard !ScreenGuideSwitchCatalog.visibilityDependsOnMac.contains(type) || makeSwitch(type).isVisible()
                        else { return nil }
                        return describe(type, modelName)
                    }
                }
            },
            known: { await MainActor.run { ScreenGuideSwitchCatalog.allowed.map { describe($0.type, $0.modelName) } } },
            perform: { action in
                // Checked again: the plan is only data by the time it gets here.
                guard let type = ScreenGuideSwitchCatalog.type(for: action.switchID) else { return .unavailable }
                let control = await MainActor.run { () -> (any SwitchProvider)? in
                    let control = makeSwitch(type)
                    return control.isVisible() ? control : nil
                }
                guard let control else { return .unavailable }
                // Without Bluetooth access the state reads as off, whatever it is.
                if type == .bluetooth, !(await bluetoothIsReadable()) { return .failed }
                let outcome = await ScreenGuideActionExecutor.perform(
                    action.isOn,
                    on: ScreenGuideSwitchControl(
                        isOn: { await control.currentStatus() },
                        set: { try await control.operateSwitch(isOn: $0) },
                        offReadingIsReliable: !ScreenGuideSwitchCatalog.unreliableOffReadings.contains(type)
                    ),
                    clock: clock,
                    failure: ScreenGuideSwitchCatalog.outcome
                )
                Logger.screenGuide.info("Switch \(type.rawValue, privacy: .public): \(String(describing: outcome), privacy: .public)")
                if outcome != .alreadySet {
                    await MainActor.run {
                        // The first updates the switch list and OnlyRemote, the second Only Control and settings.
                        NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: type)
                        NotificationCenter.default.post(name: .changeSettings, object: nil)
                    }
                }
                return outcome
            }
        )
    }
}
