//
//  HideMenubarIconsSwitch.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/6/8.
//

import Foundation
import Switches
import Defines
import Extensions
import OSLog

final class HideMenubarIconsSwitch: SwitchProvider, @unchecked Sendable {
    typealias Transition = @MainActor (Bool) async throws -> Void

    static let shared = HideMenubarIconsSwitch()
    var type: SwitchType = .hideMenubarIcons
    
    var delegate: SwitchDelegate?
    var isButtonPositionValid:(() -> Bool)?
    private(set) var transition: Transition?
    @MainActor var isActuallyExpanded: (() -> Bool)?
    private var transitionOwner: UUID?
    
    private var timer:Timer? = nil
    @MainActor private var timerGeneration = UUID()
    @MainActor private(set) var protectsOpenMenu = false
    @MainActor var isAutoCollapseScheduled: Bool { timer?.isValid == true }
    // Set when the icons were revealed without the user asking, until they are hidden again or the user decides.
    @MainActor private var hidingWasLost = false
    @MainActor private var userRevision = 0
    @MainActor private var userRequestedCollapse = false
    // Why the latest visibility change failed, so the switch row can explain it.
    @MainActor private(set) var lastFailure: MenuBarIconHidingError?

    @MainActor
    func protectOpenMenu(_ active: Bool) {
        protectsOpenMenu = active
        autoCollapseIfNeeded()
    }

    var isPointerInMenuBar: @MainActor () -> Bool = { MenuBarPointerTracker.isPointerInMenuBar() }
    @MainActor private var pointerLastInMenuBar: Date?
    @MainActor private var trackerStorage: MenuBarPointerTracker?

    @MainActor
    private var pointerTracker: MenuBarPointerTracker {
        if let trackerStorage {
            return trackerStorage
        }
        let tracker = MenuBarPointerTracker { [weak self] in
            self?.pointerLastInMenuBar = Date()
        }
        trackerStorage = tracker
        return tracker
    }
    
    @UserDefaultValue(key: UserDefaults.Key.isMenubarCollapse, defaultValue: false)
    private var isMenubarCollapse:Bool
    private var testPersistedState: Bool?
    
    init() {
        NotificationCenter.default.addObserver(forName: .changeAutoMenubarCollapseTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.timer?.invalidate()
                self?.autoCollapseIfNeeded()
            }
        }
    }

    @MainActor
    init(transition: @escaping Transition, persistedState: Bool) {
        self.transition = transition
        self.testPersistedState = persistedState
    }

    @MainActor
    func installTransition(owner: UUID, transition: @escaping Transition) {
        transitionOwner = owner
        self.transition = transition
    }

    @MainActor
    func clearTransition(owner: UUID) {
        guard transitionOwner == owner else { return }
        isActuallyExpanded = nil
        transitionOwner = nil
        transition = nil
    }

    @MainActor
    func currentStatus() async -> Bool {
        persistedState
    }

    @MainActor
    func currentInfo() async -> String {
        return ""
    }

    @MainActor
    func operateSwitch(isOn: Bool) async throws {
        recordUserRequest(isOn)
        try await changeVisibility(isOn: isOn, keepExpanded: false)
    }

    @MainActor
    func keepExpandedForManualInteraction() async {
        recordUserRequest(false)
        try? await changeVisibility(isOn: false, keepExpanded: true)
    }

    @MainActor
    private func recordUserRequest(_ isOn: Bool) {
        userRevision += 1
        userRequestedCollapse = isOn
        // A request to hide may still fail, so only its success clears the memory.
        if !isOn {
            hidingWasLost = false
        }
    }

    @MainActor
    private func changeVisibility(isOn: Bool, keepExpanded: Bool) async throws {
        lastFailure = nil
        if isOn {
            guard let isButtonPositionValid = isButtonPositionValid, isButtonPositionValid() else {
                lastFailure = .invalidMarkerPosition
                logHideFailure(String(describing: MenuBarIconHidingError.invalidMarkerPosition))
                throw SwitchError.OperationFailed
            }
        }
        
        guard let transition else {
            if isOn {
                logHideFailure("missingTransition")
            }
            throw SwitchError.OperationFailed
        }

        protectsOpenMenu = false
        do {
            try await transition(isOn)
        } catch {
            lastFailure = error as? MenuBarIconHidingError
            if isOn {
                logHideFailure(lastFailure.map { String(describing: $0) } ?? String(describing: Swift.type(of: error)))
            }
            if isOn, persistedState, isActuallyExpanded?() == true {
                hidingWasLost = true
                protectsOpenMenu = true
                setPersistedState(false)
                autoCollapseIfNeeded()
                NotificationCenter.default.post(name: .toggleMenubarCollapse, object: false)
            }
            throw SwitchError.OperationFailed
        }

        if isOn {
            hidingWasLost = false
        }
        protectsOpenMenu = keepExpanded
        setPersistedState(isOn)
        NotificationCenter.default.post(name: .toggleMenubarCollapse, object: isOn)
        autoCollapseIfNeeded()
    }

    private func logHideFailure(_ reason: String) {
        Logger.statusBar.warning("Could not hide menu bar icons: \(reason, privacy: .public)")
    }

    @MainActor
    func recoverMissingControls(owner: UUID) {
        guard transitionOwner == owner else { return }
        hidingWasLost = true
        protectsOpenMenu = true
        setPersistedState(false)
        autoCollapseIfNeeded()
        NotificationCenter.default.post(name: .toggleMenubarCollapse, object: false)
    }

    /// Hides the icons again if they were revealed by a control loss rather than by the user.
    /// - Returns: whether the icons were hidden again.
    @MainActor
    @discardableResult
    func restoreAfterInterruption(attempts: Int = 3, retryDelay: Duration = .seconds(1)) async -> Bool {
        guard persistedState == false else { return false }
        guard hidingWasLost else {
            autoCollapseIfNeeded()
            return false
        }

        // Bypasses changeVisibility so that a failed attempt leaves the bar protected.
        let revision = userRevision
        var attempt = 0
        var isFirstPass = true
        while attempt < attempts {
            if !isFirstPass {
                do {
                    try await Task.sleep(for: retryDelay)
                } catch {
                    return false
                }
            }
            isFirstPass = false
            guard !Task.isCancelled, hidingWasLost, revision == userRevision else { return false }
            // Never pull icons away from under the pointer; waiting does not use up an attempt.
            guard !isPointerInMenuBar() else { continue }
            attempt += 1
            guard isButtonPositionValid?() == true, let transition else { continue }
            do {
                try await transition(true)
            } catch {
                continue
            }
            if revision != userRevision, !userRequestedCollapse {
                // This attempt finished late; the newer expansion also has to hold for the actual bar.
                if isActuallyExpanded?() == false {
                    try? await transition(false)
                }
                return false
            }
            hidingWasLost = false
            protectsOpenMenu = false
            setPersistedState(true)
            NotificationCenter.default.post(name: .toggleMenubarCollapse, object: true)
            autoCollapseIfNeeded()
            return true
        }
        return false
    }

    @MainActor
    func resetPersistedStateAfterFailedStartup() {
        timer?.invalidate()
        trackerStorage?.stop()
        if persistedState {
            hidingWasLost = true
        }
        setPersistedState(false)
        NotificationCenter.default.post(name: .toggleMenubarCollapse, object: false)
    }
    
    func isVisible() -> Bool {
        return Preferences.shared.menubarCollaspable
    }
    
    @MainActor
    private var persistedState: Bool {
        testPersistedState ?? isMenubarCollapse
    }

    @MainActor
    private func setPersistedState(_ value: Bool) {
        if testPersistedState != nil {
            testPersistedState = value
        } else {
            isMenubarCollapse = value
        }
    }

    @MainActor
    private func autoCollapseIfNeeded() {
        timerGeneration = UUID()
        timer?.invalidate()
        trackerStorage?.stop()
        guard !protectsOpenMenu, Preferences.shared.isAutoCollapseMenubar else {return}
        guard persistedState == false else { return }
        startTimerToCollapse()
    }
    
    @MainActor
    private func startTimerToCollapse() {
        pointerLastInMenuBar = nil
        pointerTracker.start()
        scheduleCollapseCheck(after: autoCollapseInterval)
    }

    @MainActor
    private var autoCollapseInterval: TimeInterval {
        TimeInterval(Preferences.shared.autoCollapseMenubarTime)
    }

    @MainActor
    private func scheduleCollapseCheck(after delay: TimeInterval) {
        timer?.invalidate()
        let generation = timerGeneration
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.timerGeneration == generation, !self.protectsOpenMenu else { return }
                await self.collapseIfPointerStayedAway()
            }
        }
        self.timer = timer
        RunLoop.current.add(timer, forMode: .common)
    }

    @MainActor
    private func collapseIfPointerStayedAway() async {
        guard Preferences.shared.isAutoCollapseMenubar, persistedState == false else {
            pointerTracker.stop()
            return
        }
        let isPointerInMenuBar = isPointerInMenuBar()
        if isPointerInMenuBar {
            pointerLastInMenuBar = Date()
        }
        if let delay = Self.remainingAutoCollapseDelay(
            now: Date(),
            interval: autoCollapseInterval,
            isPointerInMenuBar: isPointerInMenuBar,
            pointerLastInMenuBar: pointerLastInMenuBar
        ) {
            scheduleCollapseCheck(after: delay)
            return
        }
        pointerTracker.stop()
        do {
            // Not a user request, so a failure keeps the memory of a lost hiding.
            try await changeVisibility(isOn: true, keepExpanded: false)
        } catch {
            // A denied permission or unavailable native API must leave
            // the persisted state expanded.
        }
    }

    /// How much longer to wait before hiding, or nil to hide now. The delay restarts whenever the pointer is in the menu bar, so icons stay shown while someone is using or rearranging them.
    nonisolated static func remainingAutoCollapseDelay(
        now: Date,
        interval: TimeInterval,
        isPointerInMenuBar: Bool,
        pointerLastInMenuBar: Date?
    ) -> TimeInterval? {
        if isPointerInMenuBar {
            return interval
        }
        guard let pointerLastInMenuBar else { return nil }
        let remaining = interval - now.timeIntervalSince(pointerLastInMenuBar)
        return remaining > 0 ? remaining : nil
    }
}
