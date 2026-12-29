//
//  MenuBarIconHiding.swift
//  OnlySwitch
//

import Foundation
import OnlySwitchObjC

enum MenuBarIconHidingBackend: Equatable, Sendable {
    case legacyMarkerSpacer
    case nativeVisibilityAssertion
}

enum MenuBarIconHidingError: Error, Equatable, Sendable {
    case invalidMarkerPosition
    case accessibilityDenied
    case nativeAPIUnavailable
    case nativeOperationFailed
}

struct MenuBarVisibleItems: Equatable, Sendable {
    var allowedBundleIdentifiers: [String]
    var allowedSystemItemIdentifiers: [Int]

    static let empty = Self(allowedBundleIdentifiers: [], allowedSystemItemIdentifiers: [])
}

/// Values used by MBAssessmentModeConfiguration on macOS 27.
enum MBSystemItemIdentifier: Int, CaseIterable, Sendable {
    case battery = 0
    case bluetooth = 1
    case clock = 2
    case displays = 3
    case keyboard = 4
    case volume = 5
    case wifi = 6
    case screenMirroring = 7
    case primaryBento = 8
}

@MainActor
protocol MenuBarVisibilityApplying: AnyObject {
    func applyCollapse(allowing items: MenuBarVisibleItems) async throws
    func applyExpansion() async
}

@MainActor
protocol MenuBarVisibleItemResolving: AnyObject {
    func itemsToKeepVisible() throws -> MenuBarVisibleItems
}

actor MenuBarTransitionGate {
    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        guard isLocked else {
            isLocked = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        guard waiters.isEmpty == false else {
            isLocked = false
            return
        }
        waiters.removeFirst().resume()
    }
}

@MainActor
final class MenuBarIconHidingCoordinator {
    private let operatingSystemMajorVersion: @Sendable () -> Int
    private let nativeApplier: MenuBarVisibilityApplying
    private let legacyApplier: MenuBarVisibilityApplying
    private let visibleItemResolver: MenuBarVisibleItemResolving
    private let gate = MenuBarTransitionGate()
    var controlsVisible: (() async -> Bool)?
    var controlsPresent: (() async -> Bool)?
    var onControlLoss: (() -> Void)?
    private var monitor: Task<Void, Never>?
    private var monitorID: UUID?
    private var missedControls = false
    private var isMonitoringSuspended = false
    var prepareInventory: ((Set<String>?) async -> [MenuBarRowItem])?
    var publishInventory: (([MenuBarRowItem]) -> Void)?
    // nil distinguishes a pending startup restore from a confirmed temporary reveal.
    private(set) var appliedCollapse: Bool?
    // The bundles the applied native assertion keeps visible; nil for the legacy spacer.
    private(set) var collapseAllowlist: Set<String>?

    init(
        operatingSystemMajorVersion: @escaping @Sendable () -> Int = {
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        },
        nativeApplier: MenuBarVisibilityApplying,
        legacyApplier: MenuBarVisibilityApplying,
        visibleItemResolver: MenuBarVisibleItemResolving
    ) {
        self.operatingSystemMajorVersion = operatingSystemMajorVersion
        self.nativeApplier = nativeApplier
        self.legacyApplier = legacyApplier
        self.visibleItemResolver = visibleItemResolver
    }

    var backend: MenuBarIconHidingBackend {
        operatingSystemMajorVersion() >= 27 ? .nativeVisibilityAssertion : .legacyMarkerSpacer
    }

    deinit {
        monitor?.cancel()
    }

    private func startMonitoring() {
        guard !isMonitoringSuspended,
              backend == .nativeVisibilityAssertion, controlsPresent != nil else { return }
        let id = UUID()
        monitorID = id
        monitor = Task { [weak self] in
            var delay = Duration.seconds(1)
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: delay)
                } catch { return }
                guard self?.monitorID == id else { return }
                await self?.verifyControlVisibility()
                delay = self?.missedControls == true ? .milliseconds(350) : .seconds(5)
            }
        }
    }

    private func stopMonitoring() {
        monitor?.cancel()
        monitor = nil
        monitorID = nil
        missedControls = false
    }

    /// Stops control monitoring, and keeps it stopped across new collapses, until `resumeControlMonitoring()`.
    func suspendControlMonitoring() {
        isMonitoringSuspended = true
        stopMonitoring()
    }

    /// Allows control monitoring again after `suspendControlMonitoring()`, restarting it if the bar is collapsed.
    func resumeControlMonitoring() {
        guard isMonitoringSuspended else { return }
        isMonitoringSuspended = false
        if appliedCollapse == true {
            startMonitoring()
        }
    }

    func verifyControlVisibility() async {
        guard let id = monitorID else { return }
        await gate.acquire()
        // A queued sample must never affect a replacement assertion.
        if !Task.isCancelled, id == monitorID, appliedCollapse == true,
           backend == .nativeVisibilityAssertion, let controlsPresent {
            let isPresent = await controlsPresent()
            // Monitoring may have been suspended or replaced while reading, which makes the sample meaningless.
            if id == monitorID {
                if isPresent {
                    missedControls = false
                } else if missedControls {
                    await nativeApplier.applyExpansion()
                    stopMonitoring()
                    appliedCollapse = false
                    collapseAllowlist = nil
                    publishInventory?([])
                    onControlLoss?()
                } else {
                    missedControls = true
                }
            }
        }
        await gate.release()
    }

    func setCollapsed(_ isCollapsed: Bool) async throws {
        try await transition(isCollapsed, valid: { true })
    }

    func temporary(_ collapsed: Bool, id: UUID, session: MenuBarInteractionSession) async throws {
        try await temporary(collapsed) { session.accepts(id) && !Task.isCancelled }
    }

    /// Changes visibility without touching the collapse preference, only while `isValid` holds.
    func temporary(_ collapsed: Bool, isValid: () -> Bool) async throws {
        try await transition(collapsed, valid: isValid)
    }

    private func transition(_ collapsed: Bool, valid: () -> Bool) async throws {
        await gate.acquire()
        do {
            guard valid() else { throw CancellationError() }
            try await performTransition(collapsed, valid: valid)
            guard valid() else { throw CancellationError() }
            await gate.release()
        } catch {
            await gate.release()
            throw error
        }
    }

    private func performTransition(_ isCollapsed: Bool, valid: () -> Bool) async throws {
        let applier = backend == .nativeVisibilityAssertion ? nativeApplier : legacyApplier
        guard isCollapsed else {
            stopMonitoring()
            await applier.applyExpansion()
            appliedCollapse = false
            collapseAllowlist = nil
            publishInventory?([])
            return
        }
        // An already hidden bar cannot provide a new inventory or a fresh allowlist.
        guard appliedCollapse != true else { return }

        let items: MenuBarVisibleItems
        if backend == .nativeVisibilityAssertion {
            items = try visibleItemResolver.itemsToKeepVisible()
        } else {
            items = .empty
        }
        let allowed = backend == .nativeVisibilityAssertion ? Set(items.allowedBundleIdentifiers) : nil
        let candidates = await prepareInventory?(allowed) ?? []
        // Discard provisional images on cancellation, stale layout or a failed assertion.
        defer {
            if appliedCollapse != true { publishInventory?([]) }
        }
        guard valid() else { throw CancellationError() }
        // AX discovery suspends while apps can move or appear on the menu bar.
        if backend == .nativeVisibilityAssertion, prepareInventory != nil,
           try visibleItemResolver.itemsToKeepVisible() != items {
            throw MenuBarIconHidingError.invalidMarkerPosition
        }
        try await applier.applyCollapse(allowing: items)
        // The native API may report success even when it also hid our own controls.
        // Keep the gate until rollback completes so a later command cannot race it.
        if backend == .nativeVisibilityAssertion, let controlsVisible {
            let verified = await controlsVisible()
            guard verified, valid() else {
                await applier.applyExpansion()
                appliedCollapse = false
                collapseAllowlist = nil
                if !valid() { throw CancellationError() }
                throw MenuBarIconHidingError.invalidMarkerPosition
            }
        }
        appliedCollapse = true
        collapseAllowlist = allowed
        publishInventory?(candidates)
        startMonitoring()
    }
}

@MainActor
protocol PrivateMenuBarBridging: AnyObject {
    var isAvailable: Bool { get }
    func activate(allowedSystemItems: [Int], allowedBundleIdentifiers: [String]) async throws
    func invalidate()
}

@MainActor
final class MenuBarClientCoreBridgeAdapter: PrivateMenuBarBridging {
    private let bridge: MenuBarClientCoreBridge

    init(bridge: MenuBarClientCoreBridge = MenuBarClientCoreBridge()) {
        self.bridge = bridge
    }

    var isAvailable: Bool {
        bridge.isAvailable
    }

    func activate(allowedSystemItems: [Int], allowedBundleIdentifiers: [String]) async throws {
        let numberItems: [NSNumber] = allowedSystemItems.map { NSNumber(value: $0) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            bridge.activate(
                withAllowedSystemItems: numberItems,
                allowedBundleIdentifiers: allowedBundleIdentifiers
            ) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func invalidate() {
        bridge.invalidate()
    }
}

@MainActor
final class MenuBarClientCoreVisibilityApplier: MenuBarVisibilityApplying {
    private let bridge: PrivateMenuBarBridging
    private var hasActiveAssertion = false

    init(bridge: PrivateMenuBarBridging) {
        self.bridge = bridge
    }

    func applyCollapse(allowing items: MenuBarVisibleItems) async throws {
        guard bridge.isAvailable else {
            throw MenuBarIconHidingError.nativeAPIUnavailable
        }

        let systemItems = Array(Set(items.allowedSystemItemIdentifiers)).sorted()
        guard systemItems.allSatisfy({ MBSystemItemIdentifier(rawValue: $0) != nil }) else {
            throw MenuBarIconHidingError.nativeOperationFailed
        }
        let bundleIdentifiers = Array(Set(items.allowedBundleIdentifiers)).sorted()

        if hasActiveAssertion {
            bridge.invalidate()
            hasActiveAssertion = false
        }

        do {
            try await bridge.activate(
                allowedSystemItems: systemItems,
                allowedBundleIdentifiers: bundleIdentifiers
            )
            hasActiveAssertion = true
        } catch {
            hasActiveAssertion = false
            throw MenuBarIconHidingError.nativeOperationFailed
        }
    }

    func applyExpansion() async {
        guard hasActiveAssertion else { return }
        bridge.invalidate()
        hasActiveAssertion = false
    }

    func invalidateSynchronously() {
        bridge.invalidate()
        hasActiveAssertion = false
    }
}

@MainActor
final class LegacyMarkerVisibilityApplier: MenuBarVisibilityApplying {
    private let setCollapsed: @MainActor (Bool) -> Void

    init(setCollapsed: @escaping @MainActor (Bool) -> Void) {
        self.setCollapsed = setCollapsed
    }

    func applyCollapse(allowing items: MenuBarVisibleItems) async throws {
        setCollapsed(true)
    }

    func applyExpansion() async {
        setCollapsed(false)
    }
}
