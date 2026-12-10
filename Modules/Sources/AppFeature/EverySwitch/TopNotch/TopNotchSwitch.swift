//
//  TopNotchSwitch.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2021/11/30.
//

import Defines
import Switches

/// Hide Notch: toggles the black menu-bar strip drawn by `NotchCoverController`.
final class TopNotchSwitch: SwitchProvider, @unchecked Sendable {
    weak var delegate: SwitchDelegate?
    let type: SwitchType = .topNotch

    private let isEnabled: @MainActor @Sendable () -> Bool
    private let setEnabled: @MainActor @Sendable (Bool) -> Void
    private let hasCoverableScreen: @Sendable () -> Bool

    init(
        isEnabled: @escaping @MainActor @Sendable () -> Bool = { NotchCoverController.shared.isEnabled },
        setEnabled: @escaping @MainActor @Sendable (Bool) -> Void = { NotchCoverController.shared.setEnabled($0) },
        hasCoverableScreen: @escaping @Sendable () -> Bool = { NotchCoverController.hasCoverableScreen() }
    ) {
        self.isEnabled = isEnabled
        self.setEnabled = setEnabled
        self.hasCoverableScreen = hasCoverableScreen
    }

    @MainActor
    func currentStatus() async -> Bool { isEnabled() }

    @MainActor
    func currentInfo() async -> String { "" }

    @MainActor
    func operateSwitch(isOn: Bool) async throws { setEnabled(isOn) }

    func isVisible() -> Bool { hasCoverableScreen() }
}
