//
//  ScreenCheck.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/5/21.
//

import Foundation
import AppKit
import PureColorView
import SwiftUI
import Switches

final class ScreenTestSwitch: SwitchProvider, @unchecked Sendable {
    private enum StartError: Error {
        case accessibilityDenied
        case presentationFailed
    }

    typealias Action = @MainActor () -> Void
    typealias Presenter = @MainActor (@escaping Action) -> Action?

    static let shared = ScreenTestSwitch(
        hasAccess: {
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        },
        present: { Display().present(onClose: $0) }
    )

    let type: SwitchType = .screenTest
    var delegate: SwitchDelegate?

    private let hasAccess: @MainActor () -> Bool
    private let present: Presenter
    @MainActor private var session: (id: UUID, dismiss: Action)?

    init(hasAccess: @escaping @MainActor () -> Bool, present: @escaping Presenter) {
        self.hasAccess = hasAccess
        self.present = present
    }

    @MainActor
    func currentStatus() async -> Bool { session != nil }

    func currentInfo() async -> String { "" }

    @MainActor
    func operateSwitch(isOn: Bool) async throws {
        guard isOn else {
            stop()
            return
        }
        guard session == nil else { return }
        guard hasAccess() else { throw StartError.accessibilityDenied }
        let id = UUID()
        let dismiss = present { [weak self] in
            guard self?.session?.id == id else { return }
            self?.stop()
        }
        guard let dismiss else { throw StartError.presentationFailed }
        session = (id, dismiss)
    }

    @MainActor
    private func stop() {
        let active = session
        session = nil
        active?.dismiss()
    }

    func isVisible() -> Bool { true }

    private struct Display: CurrentScreen {
        @MainActor
        func present(onClose: @escaping Action) -> Action? {
            guard let screen = getScreenWithMouse() else { return nil }
            let content = PureColorView(exitScreenTestMode: onClose)
            let view = NSHostingView(rootView: content)
            guard view.enterFullScreenMode(screen) else { return nil }
            guard content.lockKeyboard() else {
                view.exitFullScreenMode()
                return nil
            }
            return {
                content.unlockKeyboard()
                if view.isInFullScreenMode {
                    view.exitFullScreenMode()
                }
            }
        }
    }
}
