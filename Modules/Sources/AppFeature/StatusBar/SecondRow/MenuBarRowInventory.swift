import Foundation

/// The icons hidden by the current collapse. They outlive Space and screen changes
/// because they are only collected while the bar is being collapsed.
@MainActor
final class MenuBarRowInventory {
    private(set) var items: [MenuBarRowItem] = []
    private let client: MenuBarRowAX
    private var revision = UUID()

    init(client: MenuBarRowAX) {
        self.client = client
    }

    func publish(_ items: [MenuBarRowItem]) {
        self.items = items
        revision = UUID()
    }

    /// allowed: bundles the native assertion keeps visible; nil means hidden icons can't be
    /// rediscovered (legacy spacer, whose icons are off screen)
    func hidden(display: UInt32, allowed: Set<String>?) async -> [MenuBarRowItem] {
        let revision = revision
        // A newer publication or a dismissed panel makes every later result stale.
        var isStale: Bool { self.revision != revision || Task.isCancelled }

        let known = items.filter { $0.display == display }
        let current = known.isEmpty ? [] : await client.hidden(known)
        guard !isStale else { return [] }
        guard let allowed, known.isEmpty || current.count != known.count else { return current }

        // No marker limit: hidden icons report stale frames while collapsed, and the
        // allowlist with the hidden check already separates them from visible ones.
        // A system item still in the AX tree is visible, so only known ones can be hidden.
        let fresh = await client.discover(display, .greatestFiniteMagnitude, allowed).filter { !$0.isSystem }
        guard !isStale else { return [] }
        // One failed read empties `current`; confirmation drops the items that are really gone.
        let merged = Self.merge(fresh: fresh, kept: known)
        guard !merged.isEmpty else { return current }

        let confirmed = await client.hidden(merged)
        guard !isStale else { return [] }
        // A failed confirmation is often transient, so keep the candidates for the next open.
        items = items.filter { $0.display != display } + (confirmed.isEmpty ? merged : confirmed)
        return confirmed
    }

    static func merge(fresh: [MenuBarRowItem], kept: [MenuBarRowItem]) -> [MenuBarRowItem] {
        // Kept values identify the image snapshots, which equality would otherwise miss.
        let matched = fresh.map { item in
            kept.first {
                $0.bundle == item.bundle && $0.key == item.key &&
                    $0.pid == item.pid && $0.launched == item.launched
            } ?? item
        }
        // Discovery has a deadline and may not have reached every process.
        let found = Set(fresh.map(\.pid))
        // Hidden system items leave the AX tree while their shared process is still found.
        let systemKeys = Set(fresh.filter(\.isSystem).map(\.key))
        let merged = matched + kept.filter {
            $0.isSystem ? !systemKeys.contains($0.key) : !found.contains($0.pid)
        }
        return merged.enumerated().sorted { lhs, rhs in
            let left = lhs.element.captureFrame?.midX ?? .infinity
            let right = rhs.element.captureFrame?.midX ?? .infinity
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
    }
}
