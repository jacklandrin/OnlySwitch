import AppKit
import ApplicationServices
import Extensions
import MenuBarSpacing

/// Finds the running apps that have menu bar items. Needs Accessibility.
actor MenuBarOwnersReader {
    struct RunningApp: Equatable, Sendable {
        let bundleID: String
        let name: String
        let pid: Int32
        let launchDate: Date
        let bundleURL: URL?
        let bundleExists: Bool
        let hasDockIcon: Bool

        var id: String { MenuBarRestartable.id(bundleID: bundleID, pid: pid, launchDate: launchDate) }
    }

    private static let appTimeout: Float = 0.2
    private static let totalTimeout = Duration.seconds(2)

    /// System apps, OnlySwitch and its helpers are never listed, so they can never be asked to quit.
    static func isExcluded(bundleID: String, own: String?) -> Bool {
        let isOwn = own.map { bundleID == $0 || bundleID.hasPrefix($0 + ".") } ?? false
        return bundleID.isEmpty || isOwn || bundleID.hasPrefix("com.apple.")
    }

    /// Processes that can never have a user interface are not asked.
    static func isCandidate(_ policy: NSApplication.ActivationPolicy) -> Bool {
        policy != .prohibited
    }

    /// An app that hangs uses up the timeout; an immediate "cannot complete" is a refusal.
    static func isUnanswered(_ error: AXError, after elapsed: Duration) -> Bool {
        error == .cannotComplete && elapsed >= .seconds(Double(appTimeout)) / 2
    }

    /// Sorts apps that have menu bar items into those OnlySwitch may restart and those the user must.
    static func classify(
        _ apps: [RunningApp], history: MenuBarSpacingHistory, saved: Int, own: String?
    ) -> MenuBarSpacingOwners {
        var listed: [MenuBarSpacingApp] = []
        var manual = Set<String>()
        for app in apps where isExcluded(bundleID: app.bundleID, own: own) == false {
            let isHelper = app.bundleURL?.pathComponents.dropLast().contains { $0.hasSuffix(".app") } ?? false
            guard let url = app.bundleURL, MenuBarRestartable.canReopen(url), app.bundleExists, isHelper == false else {
                manual.insert(app.name)
                continue
            }
            listed.append(.init(
                id: app.id, bundleID: app.bundleID, name: app.name, hasDockIcon: app.hasDockIcon,
                isPending: history.value(at: app.launchDate) != saved,
                needsCare: MenuBarSpacingCare.needsCare(bundleID: app.bundleID, hasDockIcon: app.hasDockIcon)
            ))
        }
        let ascending: (String, String) -> Bool = { $0.localizedStandardCompare($1) == .orderedAscending }
        return .init(
            status: .complete,
            apps: listed.sorted { ascending($0.name, $1.name) },
            manualNames: manual.sorted(by: ascending)
        )
    }

    func scan(history: MenuBarSpacingHistory, saved: Int) async -> MenuBarSpacingOwners {
        guard AXIsProcessTrusted() else { return .init(status: .needsAccessibility) }
        let running = await Self.runningApps()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.totalTimeout)
        var owners: [RunningApp] = []
        var isComplete = true
        for app in running {
            guard clock.now < deadline else {
                isComplete = false
                break
            }
            switch Self.hasMenuBarItems(pid: app.pid) {
            case true?: owners.append(app)
            case false?: break
            case nil: isComplete = false
            }
        }
        var result = Self.classify(owners, history: history, saved: saved, own: Bundle.main.bundleIdentifier)
        if isComplete == false { result.status = .incomplete }
        return result
    }

    /// `nil` when the app did not answer in time.
    private static func hasMenuBarItems(pid: Int32) -> Bool? {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, appTimeout)
        let clock = ContinuousClock()
        var started = clock.now
        var bar: CFTypeRef?
        let barResult = AXUIElementCopyAttributeValue(application, kAXExtrasMenuBarAttribute as CFString, &bar)
        if isUnanswered(barResult, after: clock.now - started) { return nil }
        guard barResult == .success, let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return false }
        let element = unsafeDowncast(bar, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(element, appTimeout)
        started = clock.now
        var children: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        if isUnanswered(result, after: clock.now - started) { return nil }
        return result == .success && (children as? [AXUIElement])?.isEmpty == false
    }

    @MainActor private static func runningApps() -> [RunningApp] {
        let own = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, isCandidate(app.activationPolicy), let bundleID = app.bundleIdentifier,
                  MenuBarRowProcess.isEligible(bundle: bundleID, own: own, allowed: nil),
                  isExcluded(bundleID: bundleID, own: own) == false,
                  let launched = MenuBarRowProcess.launchDate(of: app) else { return nil }
            let url = app.bundleURL
            return RunningApp(
                bundleID: bundleID, name: app.localizedName ?? bundleID, pid: app.processIdentifier,
                launchDate: launched, bundleURL: url,
                bundleExists: url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false,
                hasDockIcon: app.activationPolicy == .regular
            )
        }
    }
}
