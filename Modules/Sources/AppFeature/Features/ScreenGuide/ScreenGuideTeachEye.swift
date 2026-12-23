import ApplicationServices
import Dispatch
import ScreenGuide

/// Reads the front app for a lesson. Its backend has no call that changes anything, so a lesson cannot act.
actor ScreenGuideTeachEye<Reader: ScreenGuideAXReading> {
    typealias Walker = ScreenGuideAXWalker<Reader>

    struct Environment: Sendable {
        /// `pid` is 0 while OnlySwitch itself is in front.
        var context: ScreenGuideContext
        var bundleID: String?
        var isTrusted: Bool
        var isSecureInputOn: Bool
    }

    /// Accessibility calls block, which the shared threads of Swift concurrency must not.
    private let queue = DispatchSerialQueue(label: "jacklandrin.OnlySwitch.ScreenGuideTeachEye")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let reader: Reader
    private let environment: @Sendable () async -> Environment
    private let windows: @Sendable (pid_t) async -> [ScreenGuideWindows.Window]
    private let openMenus: @Sendable (pid_t) async -> Int
    private var window: Reader.Node?
    private var target: Walker.Entry?

    private static var budget: Duration { .milliseconds(2500) }

    init(
        reader: Reader, environment: @escaping @Sendable () async -> Environment,
        windows: @escaping @Sendable (pid_t) async -> [ScreenGuideWindows.Window], openMenus: @escaping @Sendable (pid_t) async -> Int
    ) {
        self.reader = reader; self.environment = environment; self.windows = windows; self.openMenus = openMenus
    }

    func surroundings() async -> ScreenGuideTeachSurroundings { surroundings(await environment()) }

    private func surroundings(_ environment: Environment) -> ScreenGuideTeachSurroundings {
        let pid = environment.context.pid
        var result = ScreenGuideTeachSurroundings(
            context: pid > 0 ? environment.context : nil, bundleID: environment.bundleID, isSecureInputOn: environment.isSecureInputOn
        )
        // Nothing is asked of an app that must not be looked at.
        if environment.isTrusted, ScreenGuideTeachPolicy.pause(in: result) == nil { result.isSecretFocused = isSecretFocused(pid) }
        return result
    }

    /// Reads what the field is, never what is in it. Without an answer, the system's secure input still tells.
    private func isSecretFocused(_ pid: pid_t) -> Bool {
        guard case let .values(app) = reader.read([kAXFocusedUIElementAttribute], of: reader.application(pid)),
              case let .node(node) = app[kAXFocusedUIElementAttribute],
              case let .values(values) = reader.read([
                  kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute,
                  kAXIdentifierAttribute, kAXTitleUIElementAttribute,
              ], of: node) else { return false }
        func text(_ attribute: String) -> String { if case let .text(text) = values[attribute] { text } else { "" } }
        var facts = ScreenGuideElementFacts(pid: pid, role: text(kAXRoleAttribute), frame: .zero)
        facts.subrole = text(kAXSubroleAttribute)
        facts.labels = [text(kAXTitleAttribute), text(kAXDescriptionAttribute)]
        if facts.labels.allSatisfy(\.isEmpty), case let .node(label) = values[kAXTitleUIElementAttribute] {
            facts.labels = [(try? Walker(backend: reader, pid: pid).name(of: label)) ?? ""]
        }
        facts.placeholder = text(kAXPlaceholderValueAttribute)
        facts.identifier = text(kAXIdentifierAttribute)
        // A password that is being shown is no longer a secure field.
        return facts.isSecure || facts.isText && ScreenGuideActPolicy.namesPassword(facts)
    }

    func scene(_ context: ScreenGuideContext) async -> ScreenGuideTeachScene {
        window = nil
        target = nil
        let onScreen = await windows(context.pid)
        let isTrusted = await environment().isTrusted
        var scene = ScreenGuideTeachScene(pid: context.pid, title: nil, windows: Set(onScreen.map(\.id)), windowID: context.windowID)
        guard isTrusted else { return scene }
        let walker = Walker(backend: reader, pid: context.pid)
        window = (try? walker.root(in: onScreen))?.window
        scene.title = title()
        scene.menus = walker.menuBar().map(\.name)
        return scene
    }

    private func title() -> String? {
        guard let window, case let .values(values) = reader.read([kAXTitleAttribute], of: window) else { return nil }
        return if case let .text(title) = values[kAXTitleAttribute] { title } else { "" }
    }

    func aim(_ proposal: ScreenGuideTeachProposal, _ context: ScreenGuideContext, captured: CGRect) async -> ScreenGuideTeachAim {
        target = nil
        let onScreen = await windows(context.pid)
        let isTrusted = await environment().isTrusted
        let walker = Walker(backend: reader, pid: context.pid)
        if let menu = proposal.menu {
            guard isTrusted, let item = walker.menuBar().first(where: { ScreenGuideTargetResolver.isSameLabel($0.name, menu) })
            else { return ScreenGuideTeachAim() }
            return ScreenGuideTeachAim(name: item.name, highlight: item.frame)
        }
        guard let hint = proposal.target, let frame = onScreen.first(where: { $0.id == context.windowID })?.frame
        else { return ScreenGuideTeachAim() }
        var entries: [(Walker.Entry, ScreenGuideElementFacts)] = []
        if isTrusted, let root = try? walker.root(in: onScreen), root.screenWindow.id == context.windowID {
            entries = walker.windowEntries(root, includesMenus: false, until: .now + Self.budget).entries
        }
        let elements = entries.map { ScreenGuideElement(labels: $0.1.labels, role: $0.1.role, frame: $0.1.frame) }
        guard let found = ScreenGuideTargetResolver.target(for: hint, elements: elements, captured: captured, current: frame)
        else { return ScreenGuideTeachAim() }
        var aim = ScreenGuideTeachAim(highlight: found.frame, windowFrame: frame)
        if let index = found.index {
            let facts = entries[index].1
            target = Walker.Entry(node: entries[index].0.node)
            aim.name = facts.name
            aim.roleDescription = facts.roleDescription
            aim.isText = facts.isText
        }
        return aim
    }

    func snapshot(clicks: [CGPoint]) async -> ScreenGuideTeachSnapshot {
        let environment = await environment()
        let onScreen = await windows(environment.context.pid)
        let menus = await openMenus(environment.context.pid)
        var snapshot = ScreenGuideTeachSnapshot(surroundings: surroundings(environment))
        guard ScreenGuideTeachPolicy.pause(in: snapshot.surroundings) == nil else { return snapshot }
        snapshot.windows = Set(onScreen.map(\.id))
        snapshot.windowFrame = onScreen.first { $0.id == environment.context.windowID }?.frame
        snapshot.openMenus = menus
        snapshot.clicks = clicks
        guard environment.isTrusted else { return snapshot }
        snapshot.title = title()
        if let target { snapshot.target = read(target, pid: environment.context.pid) }
        return snapshot
    }

    private func read(_ entry: Walker.Entry, pid: pid_t) -> ScreenGuideTeachSnapshot.Target {
        switch Walker(backend: reader, pid: pid).facts(of: entry, in: nil) {
        case .gone: return .gone
        case .unanswered: return .unknown
        case let .found(facts, _):
            var hasher = Hasher()
            hasher.combine(facts.labels)
            hasher.combine(facts.value)
            hasher.combine(facts.hasLongValue)
            // Tells typing apart in a text that is too long to read. Otherwise placing the cursor would count as typing.
            hasher.combine(facts.hasLongValue ? facts.selection : nil)
            return .found(.init(
                contents: hasher.finalize(), isEnabled: facts.isEnabled, isFocused: facts.isFocused, frame: facts.frame
            ))
        }
    }
}
