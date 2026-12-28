//
//  MenuBarSessionMonitor.swift
//  OnlySwitch
//

import AppKit

/// Reports when sleep, lock or display changes make the menu bar unreliable, and when it has settled again.
@MainActor
final class MenuBarSessionMonitor {
    enum Event: CaseIterable, Sendable {
        case systemWillSleep
        case systemDidWake
        case displaysDidSleep
        case displaysDidWake
        case sessionDidResign
        case sessionDidBecomeActive
        case screenLocked
        case screenUnlocked
        case screensChanged
    }

    private enum Blocker {
        case systemSleep
        case displaySleep
        case inactiveSession
        case lockedScreen
    }

    private let settle: @MainActor () async throws -> Void
    private let onSuspend: @MainActor () -> Void
    private let onSettled: @MainActor () async -> Void
    private var blockers: Set<Blocker> = []
    private var settling: Task<Void, Never>?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    init(
        settle: @escaping @MainActor () async throws -> Void = { try await Task.sleep(for: .seconds(3)) },
        onSuspend: @escaping @MainActor () -> Void,
        onSettled: @escaping @MainActor () async -> Void
    ) {
        self.settle = settle
        self.onSuspend = onSuspend
        self.onSettled = onSettled
    }

    isolated deinit {
        settling?.cancel()
        for observer in observers {
            observer.center.removeObserver(observer.token)
        }
    }

    func handle(_ event: Event) {
        switch event {
        case .systemWillSleep:
            blockers.insert(.systemSleep)
        case .systemDidWake:
            blockers.remove(.systemSleep)
        case .displaysDidSleep:
            blockers.insert(.displaySleep)
        case .displaysDidWake:
            // Lit displays prove the system is awake, even if its wake notification never arrives.
            blockers.subtract([.displaySleep, .systemSleep])
        case .sessionDidResign:
            blockers.insert(.inactiveSession)
        case .sessionDidBecomeActive:
            blockers.remove(.inactiveSession)
        case .screenLocked:
            blockers.insert(.lockedScreen)
        case .screenUnlocked:
            // Only someone at an awake, active session can unlock.
            blockers.removeAll()
        case .screensChanged:
            break
        }

        settling?.cancel()
        settling = nil
        onSuspend()
        guard blockers.isEmpty else { return }
        settling = Task { [settle, onSettled] in
            do {
                try await settle()
                try Task.checkCancellation()
            } catch {
                return
            }
            await onSettled()
        }
    }

    func startObserving() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(NSWorkspace.willSleepNotification, in: workspace, as: .systemWillSleep)
        observe(NSWorkspace.didWakeNotification, in: workspace, as: .systemDidWake)
        observe(NSWorkspace.screensDidSleepNotification, in: workspace, as: .displaysDidSleep)
        observe(NSWorkspace.screensDidWakeNotification, in: workspace, as: .displaysDidWake)
        observe(NSWorkspace.sessionDidResignActiveNotification, in: workspace, as: .sessionDidResign)
        observe(NSWorkspace.sessionDidBecomeActiveNotification, in: workspace, as: .sessionDidBecomeActive)
        let distributed = DistributedNotificationCenter.default()
        observe(Notification.Name("com.apple.screenIsLocked"), in: distributed, as: .screenLocked)
        observe(Notification.Name("com.apple.screenIsUnlocked"), in: distributed, as: .screenUnlocked)
        observe(NSApplication.didChangeScreenParametersNotification, in: .default, as: .screensChanged)
    }

    private func observe(_ name: Notification.Name, in center: NotificationCenter, as event: Event) {
        // Delivered on the main queue and handled at once, so suspension precedes any queued visibility sample.
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        observers.append((center, token))
    }
}
