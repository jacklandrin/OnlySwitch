import AppKit
import ApplicationServices
import Darwin
import Extensions

struct MenuBarRowAX: Sendable {
    enum ItemAction: CaseIterable, Sendable {
        case press
        case showMenu

        var name: String {
            switch self {
            case .press: kAXPressAction as String
            case .showMenu: kAXShowMenuAction as String
            }
        }
    }

    enum ActivationResult: Equatable, Sendable {
        case unavailable
        case finished
        case unconfirmed

        var requiresReveal: Bool { self == .unavailable }
    }

    var discover: @Sendable (UInt32, CGFloat, Set<String>?) async -> [MenuBarRowItem]
    var activate: @Sendable (MenuBarRowItem, MenuBarActivationContext) async -> ActivationResult
    var showMenu: @Sendable (MenuBarRowItem, MenuBarActivationContext) async -> ActivationResult = { _, _ in
        .unavailable
    }
    var closePopup: @Sendable (MenuBarRowItem, MenuBarPopupTracker) async -> Void = { _, _ in }
    var hidden: @Sendable ([MenuBarRowItem]) async -> [MenuBarRowItem] = { $0 }
    var menu: @Sendable (MenuBarRowItem) async -> MenuBarMenuSnapshot? = { _ in nil }
    var pick: @Sendable (MenuBarRowItem, MenuBarMenuSnapshot, Int) async -> Bool = { _, _, _ in false }

    static let live: Self = {
        let reader = MenuBarRowAXReader()
        return Self(
            discover: { display, markerX, allowed in
                guard AXIsProcessTrusted(), !Task.isCancelled else { return [] }
                let applications = await MenuBarRowProcess.running(excluding: allowed)
                let system = await MenuBarRowProcess.systemAgent()
                return await reader.discover(
                    applications, system: system, display: display, markerX: markerX, allowed: allowed
                )
            },
            activate: { item, context in await reader.activate(item, action: .press, context: context) },
            showMenu: { item, context in await reader.activate(item, action: .showMenu, context: context) },
            closePopup: { item, tracker in await reader.closePopup(item, tracker: tracker) },
            hidden: { items in
                guard let display = items.first?.display, !Task.isCancelled else { return [] }
                do {
                    try await Task.sleep(for: .milliseconds(100))
                } catch {
                    return []
                }
                guard AXIsProcessTrusted(), CGDisplayIsActive(display) != 0 else { return [] }
                if #available(macOS 27, *) {
                    return await reader.hiddenByAssertion(items, display: display)
                }
                return await reader.hiddenBySpacer(items)
            },
            menu: { item in await reader.menu(of: item) },
            pick: { item, snapshot, id in await reader.pick(item, snapshot: snapshot, entry: id) }
        )
    }()

    static func select(
        _ records: [(MenuBarRowItem, CGFloat)], markerX: CGFloat, own: String, allowed: Set<String>?
    ) -> [MenuBarRowItem] {
        let counts = Dictionary(grouping: records, by: { $0.0 })
        return records.filter { item, x in
            // The agent is always allowed; its items are hidden by system identifier instead.
            x.isFinite && x < markerX && item.bundle != own &&
            (item.isSystem || allowed?.contains(item.bundle) != true) && counts[item]?.count == 1
        }.sorted { $0.1 < $1.1 }.map { $0.0 }
    }

    static func matches(_ item: MenuBarRowItem, bundle: String?, launched: Date?) -> Bool {
        item.launched != nil && item.launched == launched && item.bundle == bundle
    }

    struct Layout {
        private var previous: CGRect?
        private var attempted = false

        mutating func ready(_ frame: CGRect?) -> Bool {
            defer { previous = frame }
            return frame != nil && frame == previous
        }

        mutating func pressOnce(matching frames: [CGRect], press: () -> Bool) -> Bool {
            guard !attempted, !Task.isCancelled, frames.count == 1, frames.first == previous else { return false }
            attempted = true
            return press()
        }
    }

    struct MenuLifecycle {
        private(set) var opened = false

        static func isOpen(
            expanded: Bool?, selected: @autoclosure () -> Bool?, hasMenu: @autoclosure () -> Bool?
        ) -> Bool? {
            // Some apps keep an AXMenu child attached even while the menu is closed.
            expanded ?? selected() ?? hasMenu()
        }

        static func shouldObserve(after result: AXError) -> Bool {
            // A synchronous menu can outlast the AX timeout even when the press was delivered.
            // Some apps open their panel and still report a generic failure.
            result == .success || result == .cannotComplete || result == .failure
        }

        static func pressFailure(after result: AXError) -> ActivationResult? {
            if shouldObserve(after: result) { return nil }
            switch result {
            case .actionUnsupported, .notImplemented: return .unavailable
            default: return .unconfirmed
            }
        }

        mutating func finished(open: Bool) -> Bool {
            if open { opened = true }
            return opened && !open
        }
    }
}

struct MenuBarRowProcess: Sendable {
    static let inputMenuBundle = "com.apple.TextInputMenuAgent"

    let bundle: String
    let name: String
    let pid: Int32
    let launched: Date

    static func isEligible(bundle: String, own: String?, allowed: Set<String>?) -> Bool {
        !bundle.isEmpty && bundle != own && allowed?.contains(bundle) != true &&
            (bundle == inputMenuBundle || !bundle.hasPrefix("com.apple."))
    }

    @MainActor static func running(excluding allowed: Set<String>?) -> [Self] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, let bundle = app.bundleIdentifier,
                  isEligible(bundle: bundle, own: Bundle.main.bundleIdentifier, allowed: allowed),
                  let launched = launchDate(of: app) else { return nil }
            let name: String
            switch bundle {
            case inputMenuBundle: name = "Keyboard".localized()
            case "com.stablyai.orca.menu-bar": name = "Orca"
            default:
                guard let localizedName = app.localizedName else { return nil }
                name = localizedName
            }
            return Self(bundle: bundle, name: name, pid: app.processIdentifier, launched: launched)
        }
    }

    @MainActor static func systemAgent() -> Self? {
        let bundle = MenuBarSystemItem.agentBundle
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first,
              !app.isTerminated, let launched = launchDate(of: app) else { return nil }
        return Self(bundle: bundle, name: app.localizedName ?? "", pid: app.processIdentifier, launched: launched)
    }

    static func valid(_ item: MenuBarRowItem) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: item.pid), !app.isTerminated else { return false }
        return MenuBarRowAX.matches(item, bundle: app.bundleIdentifier, launched: launchDate(of: app))
    }

    // Some menu helpers have no Launch Services date. Never rely on a reusable PID alone.
    private static func launchDate(of app: NSRunningApplication) -> Date? {
        if let date = app.launchDate { return date }
        let pid = app.processIdentifier
        guard pid > 0 else { return nil }
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0,
              size == MemoryLayout<kinfo_proc>.size, info.kp_proc.p_pid == pid,
              !app.isTerminated else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        guard start.tv_sec > 0, (0..<1_000_000).contains(start.tv_usec) else { return nil }
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }
}
