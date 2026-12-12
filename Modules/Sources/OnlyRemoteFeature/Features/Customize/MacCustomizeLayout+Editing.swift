import Foundation
import RemoteCore

/// A displayed module: a stored entry whose kind this build knows, with its size clamped to the kind.
struct RemoteCustomizeModule: Equatable, Identifiable, Sendable {
    let id: String
    let kind: RemoteCustomizeModuleKind
    let size: RemoteCustomizeModuleSize
    let title: String?
}

extension MacCustomizeLayout {
    /// Modules in display order: known kinds only, the first entry of each id, sizes clamped.
    var modules: [RemoteCustomizeModule] {
        var seen = Set<String>()
        return entries.compactMap { entry in
            guard seen.insert(entry.id).inserted,
                  let kind = RemoteCustomizeModuleKind(persistentID: entry.id) else { return nil }
            return RemoteCustomizeModule(id: entry.id, kind: kind, size: kind.clampedSize(entry.size), title: entry.title)
        }
    }

    /// The first layout for a Mac: the Controls tab's tiles in their order, so the page is not empty.
    static func seeded(macID: UUID, dashboard: MacDashboardLayout?, catalog: RemoteCatalogCache?) -> Self {
        guard let dashboard else { return RemoteDefaultControls.customize(macID: macID, catalog: catalog) }
        let ordered = dashboard.order.filter(dashboard.selectedControlIDs.contains)
        let remaining = dashboard.selectedControlIDs.subtracting(ordered).sorted {
            RemoteCustomizeModuleKind.control($0).persistentID < RemoteCustomizeModuleKind.control($1).persistentID
        }
        let titles = Dictionary(
            (catalog?.controls ?? []).map { ($0.id, $0.localizedTitle) },
            uniquingKeysWith: { first, _ in first }
        )
        var seen = Set<RemoteControlID>()
        let entries = (ordered + remaining).filter { seen.insert($0).inserted }.map { id in
            let kind = RemoteCustomizeModuleKind.control(id)
            return Entry(id: kind.persistentID, size: kind.defaultSize, title: titles[id])
        }
        return Self(macID: macID, entries: entries)
    }

    mutating func add(_ kind: RemoteCustomizeModuleKind, title: String?) {
        guard entries.contains(where: { $0.id == kind.persistentID }) == false else { return }
        entries.append(.init(id: kind.persistentID, size: kind.defaultSize, title: title))
    }

    mutating func remove(id: String) {
        entries.removeAll { $0.id == id }
    }

    mutating func resize(id: String, to size: RemoteCustomizeModuleSize) {
        guard let kind = RemoteCustomizeModuleKind(persistentID: id),
              kind.allowedSizes.contains(size),
              let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].size = size
    }

    /// Offsets index `modules` (what the user sees), with `Array.move(fromOffsets:toOffset:)` semantics.
    /// Entries that are not displayed (unknown kinds, duplicates) move to the end and are never lost.
    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var order = modules.map(\.id)
        order.moveElements(fromOffsets: source, toOffset: destination)
        var remaining = entries
        var moved: [Entry] = []
        for id in order {
            if let index = remaining.firstIndex(where: { $0.id == id }) {
                moved.append(remaining.remove(at: index))
            }
        }
        entries = moved + remaining
    }

    mutating func moveByOne(id: String, forward: Bool) {
        let displayed = modules.map(\.id)
        guard let index = displayed.firstIndex(of: id),
              forward ? index + 1 < displayed.count : index > 0 else { return }
        // `toOffset` follows `Array.move` semantics: one step forward is `index + 2`.
        move(fromOffsets: [index], toOffset: forward ? index + 2 : index - 1)
    }
}

private extension Array {
    /// Same semantics as SwiftUI's `move(fromOffsets:toOffset:)`, without importing SwiftUI.
    mutating func moveElements(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { self[$0] }
        let adjusted = destination - source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { remove(at: index) }
        insert(contentsOf: moving, at: Swift.min(Swift.max(adjusted, 0), count))
    }
}
