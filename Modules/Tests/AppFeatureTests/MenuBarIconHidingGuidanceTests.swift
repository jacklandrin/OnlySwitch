//
//  MenuBarIconHidingGuidanceTests.swift
//  OnlySwitchTests
//

import Defines
import Foundation
import Testing
@testable import AppFeature

private let allHidingErrors: [MenuBarIconHidingError] = [
    .invalidMarkerPosition, .accessibilityDenied, .nativeAPIUnavailable, .nativeOperationFailed
]
private let allPanes: [AccessibilityPermissionPane] = [.accessibility, .protectionOverride]

struct AccessibilityPermissionPaneTests {
    @Test("macOS 27.3 moves the permission to System & App Protection Override", arguments: [
        (26, 9, AccessibilityPermissionPane.accessibility),
        (27, 0, .accessibility),
        (27, 2, .accessibility),
        (27, 3, .protectionOverride),
        (27, 4, .protectionOverride),
        (28, 0, .protectionOverride)
    ])
    func paneFollowsVersion(major: Int, minor: Int, expected: AccessibilityPermissionPane) {
        let version = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
        #expect(AccessibilityPermissionPane(version: version) == expected)
    }
}

@MainActor
struct HideMenubarIconsSwitchFailureTests {
    @Test("a transition failure is kept while the generic error is thrown", arguments: allHidingErrors)
    func keepsTransitionFailure(failure: MenuBarIconHidingError) async {
        let sut = makeSwitch { _ in throw failure }

        await #expect(throws: SwitchError.OperationFailed) { try await sut.operateSwitch(isOn: true) }

        #expect(sut.lastFailure == failure)
    }

    @Test("an invalid marker position is reported without running the transition")
    func reportsInvalidMarkerPosition() async {
        let sut = makeSwitch { _ in Issue.record("The transition must not run") }
        sut.isButtonPositionValid = { false }

        await #expect(throws: SwitchError.OperationFailed) { try await sut.operateSwitch(isOn: true) }

        #expect(sut.lastFailure == .invalidMarkerPosition)
    }

    @Test("cancellation replaces an earlier failure with none")
    func cancellationIsNotAFailure() async {
        let error = TestMutex<any Error>(MenuBarIconHidingError.nativeOperationFailed)
        let sut = makeSwitch { _ in throw error.withLock { $0 } }
        await #expect(throws: SwitchError.OperationFailed) { try await sut.operateSwitch(isOn: true) }
        #expect(sut.lastFailure == .nativeOperationFailed)

        error.withLock { $0 = CancellationError() }
        await #expect(throws: SwitchError.OperationFailed) { try await sut.operateSwitch(isOn: true) }

        #expect(sut.lastFailure == nil)
    }

    @Test("a later success clears the failure")
    func successClearsFailure() async throws {
        let failure = TestMutex<MenuBarIconHidingError?>(.accessibilityDenied)
        let sut = makeSwitch { _ in
            if let failure = failure.withLock({ $0 }) { throw failure }
        }
        await #expect(throws: SwitchError.OperationFailed) { try await sut.operateSwitch(isOn: true) }
        #expect(sut.lastFailure == .accessibilityDenied)

        failure.withLock { $0 = nil }
        try await sut.operateSwitch(isOn: true)

        #expect(sut.lastFailure == nil)
    }
}

@MainActor
struct HideMenubarIconsSwitchBarTests {
    @Test("a failed hide turns the row off and explains why", arguments: allHidingErrors)
    func failedHideShowsAlert(failure: MenuBarIconHidingError) async {
        let model = makeModel(makeSwitch { _ in throw failure })
        // Start from "on" to prove a failure restores the real state.
        model.isOn = true

        await model.doSwitch(isOn: true)

        #expect(model.privilegedHelperRecovery == .menuBarIconHiding(failure))
        #expect(model.isOn == false)
        #expect(model.processing == false)
    }

    @Test("a cancelled hide turns the row off without an alert")
    func cancelledHideShowsNoAlert() async {
        let model = makeModel(makeSwitch { _ in throw CancellationError() })
        model.isOn = true

        await model.doSwitch(isOn: true)

        #expect(model.privilegedHelperRecovery == nil)
        #expect(model.isOn == false)
    }

    @Test("a failed reveal restores the row without an alert")
    func failedRevealShowsNoAlert() async {
        let sut = makeSwitch(persistedState: true) { _ in throw MenuBarIconHidingError.nativeOperationFailed }
        let model = makeModel(sut)
        model.isOn = false

        await model.doSwitch(isOn: false)

        #expect(sut.lastFailure == .nativeOperationFailed)
        #expect(model.privilegedHelperRecovery == nil)
        #expect(model.isOn)
    }

    @Test("opening the permission settings dismisses the alert")
    func opensPermissionSettings() {
        let opened = TestMutex<[URL]>([])
        let model = makeModel(makeSwitch { _ in }) { url in opened.withLock { $0.append(url) } }
        model.privilegedHelperRecovery = .menuBarIconHiding(.accessibilityDenied)

        model.openMenuBarPermissionSettings()

        #expect(opened.withLock { $0 } == [AccessibilityPermissionPane.settingsURL])
        #expect(model.privilegedHelperRecovery == nil)
    }
}

@MainActor
struct HideMenubarIconsPermissionSettingsTests {
    @Test("the settings page names the pane of the running system", arguments: allPanes)
    func exposesPaneTexts(pane: AccessibilityPermissionPane) {
        let vm = HideMenubarIconsSettingVM(permissionPane: pane, openURL: { _ in })
        let texts = [vm.permissionRequirementKey, vm.permissionRetryKey, vm.secondRowExplanationKey]

        #expect(texts == [pane.requirementKey, pane.retryKey, pane.secondRowKey])
        for text in texts {
            #expect(text.contains("System & App Protection Override") == (pane == .protectionOverride))
        }
    }

    @Test("the settings button opens the permission pane")
    func opensPermissionSettings() {
        let opened = TestMutex<[URL]>([])
        let vm = HideMenubarIconsSettingVM(openURL: { url in opened.withLock { $0.append(url) } })

        vm.openPermissionSettings()

        #expect(opened.withLock { $0 } == [AccessibilityPermissionPane.settingsURL])
    }
}

@MainActor
struct LoggingMenuBarBridgeTests {
    @Test("calls and availability reach the wrapped bridge", arguments: [true, false])
    func forwardsCalls(isAvailable: Bool) async throws {
        let bridge = BridgeSpy(isAvailable: isAvailable)
        let sut = LoggingMenuBarBridge(wrapping: bridge)

        try await sut.activate(allowedSystemItems: [2, 8], allowedBundleIdentifiers: ["a.b", "c.d"])
        #expect(bridge.invalidationCount == 0)
        sut.invalidate()

        #expect(sut.isAvailable == isAvailable)
        #expect(bridge.systemItems == [[2, 8]])
        #expect(bridge.bundleIdentifiers == [["a.b", "c.d"]])
        #expect(bridge.invalidationCount == 1)
    }

    @Test("the original activation error is rethrown")
    func rethrowsOriginalError() async {
        let original = NSError(domain: "MenuBarClientCore", code: 42)
        let sut = LoggingMenuBarBridge(wrapping: BridgeSpy(isAvailable: true, error: original))

        do {
            try await sut.activate(allowedSystemItems: [], allowedBundleIdentifiers: [])
            Issue.record("Expected the activation to fail")
        } catch {
            #expect(error as NSError === original)
        }
    }
}

struct MenuBarIconHidingLocalizationTests {
    private static let alertTitle = "Menu bar icons could not be hidden"

    /// Texts added with the guidance; the other keys it returns existed before.
    private static let addedKeys = [
        alertTitle,
        AccessibilityPermissionPane.protectionOverride.requirementKey,
        AccessibilityPermissionPane.protectionOverride.retryKey,
        AccessibilityPermissionPane.protectionOverride.secondRowKey,
        MenuBarIconHidingError.invalidMarkerPosition.messageKey(pane: .protectionOverride),
        MenuBarIconHidingError.nativeAPIUnavailable.messageKey(pane: .protectionOverride),
        MenuBarIconHidingError.nativeOperationFailed.messageKey(pane: .accessibility),
        MenuBarIconHidingError.nativeOperationFailed.messageKey(pane: .protectionOverride)
    ]

    @Test("every guidance text is in the string catalog")
    func everyKeyExists() throws {
        let paneKeys = allPanes.flatMap { [$0.requirementKey, $0.retryKey, $0.secondRowKey] }
        let messageKeys = allPanes.flatMap { pane in allHidingErrors.map { $0.messageKey(pane: pane) } }
        let missing = Set(paneKeys + messageKeys + [Self.alertTitle]).subtracting(try catalog().keys)

        #expect(missing.isEmpty, "Not in Localizable.xcstrings: \(missing.sorted())")
    }

    @Test("added texts are translated into every language", arguments: addedKeys)
    func addedTextIsTranslated(key: String) throws {
        let languages = [
            "cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko",
            "nl", "pl", "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant"
        ]
        let entry = try #require(try catalog()[key] as? [String: Any])
        let localizations = try #require(entry["localizations"] as? [String: Any])

        for language in languages {
            let unit = (localizations[language] as? [String: Any])?["stringUnit"] as? [String: Any]
            let value = unit?["value"] as? String ?? ""
            #expect(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false, "Empty in \(language)")
            #expect(unit?["state"] as? String == "translated", "Not translated in \(language)")
            #expect((value == key) == (language == "en"), "Unexpected \(language) value: \(value)")
        }
    }

    private func catalog() throws -> [String: Any] {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Localization/Localizable.xcstrings")
        let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try #require(root["strings"] as? [String: Any])
    }
}

@MainActor
private func makeSwitch(
    persistedState: Bool = false,
    transition: @escaping HideMenubarIconsSwitch.Transition
) -> HideMenubarIconsSwitch {
    let sut = HideMenubarIconsSwitch(transition: transition, persistedState: persistedState)
    sut.isButtonPositionValid = { true }
    return sut
}

@MainActor
private func makeModel(
    _ provider: HideMenubarIconsSwitch,
    openURL: @escaping @MainActor @Sendable (URL) -> Void = { _ in Issue.record("Settings must not open") }
) -> SwitchBarVM {
    SwitchBarVM(switchOperator: provider, pasteboard: .init { _ in true }, openURL: openURL)
}

@MainActor
private final class BridgeSpy: PrivateMenuBarBridging {
    let isAvailable: Bool
    private let error: NSError?
    private(set) var systemItems: [[Int]] = []
    private(set) var bundleIdentifiers: [[String]] = []
    private(set) var invalidationCount = 0

    init(isAvailable: Bool, error: NSError? = nil) {
        self.isAvailable = isAvailable
        self.error = error
    }

    func activate(allowedSystemItems: [Int], allowedBundleIdentifiers: [String]) async throws {
        systemItems.append(allowedSystemItems)
        bundleIdentifiers.append(allowedBundleIdentifiers)
        if let error { throw error }
    }

    func invalidate() {
        invalidationCount += 1
    }
}
