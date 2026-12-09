import Foundation

public extension OnlyControlLayout {
    /// Builds the first layout from the legacy order weights. Modules the user had already ordered
    /// keep their relative order; modules without a legacy weight follow, by default weight.
    static func migrated(orderWeights: [String: Int], catalog: [OnlyControlCatalogEntry]) -> Self {
        func sortKey(_ item: (offset: Int, element: OnlyControlCatalogEntry)) -> [Int] {
            if let weight = item.element.legacyOrderKey.flatMap({ orderWeights[$0] }) {
                return [0, weight, item.offset]
            }
            return [1, item.element.defaultWeight, item.offset]
        }
        let ordered = catalog.enumerated()
            .filter { $0.element.kind.isAutoIncluded }
            .sorted { sortKey($0).lexicographicallyPrecedes(sortKey($1)) }
            .map { Entry(id: $0.element.id, size: $0.element.kind.defaultSize) }
        return Self(entries: ordered)
    }

    func resolved(catalog: [OnlyControlCatalogEntry]) -> [OnlyControlResolvedModule] {
        let byID = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var result: [OnlyControlResolvedModule] = []
        for entry in entries {
            guard !seen.contains(entry.id), let catalogEntry = byID[entry.id] else { continue }
            seen.insert(entry.id)
            result.append(.init(id: entry.id, kind: catalogEntry.kind,
                                size: catalogEntry.kind.clampedSize(entry.size), entry: catalogEntry))
        }
        for catalogEntry in catalog where catalogEntry.kind.isAutoIncluded
            && !seen.contains(catalogEntry.id) && !removedIDs.contains(catalogEntry.id) {
            seen.insert(catalogEntry.id)
            result.append(.init(id: catalogEntry.id, kind: catalogEntry.kind,
                                size: catalogEntry.kind.defaultSize, entry: catalogEntry))
        }
        return result
    }

    mutating func add(_ kind: OnlyControlModuleKind) {
        removedIDs.remove(kind.persistentID)
        guard !entries.contains(where: { $0.id == kind.persistentID }) else { return }
        entries.append(.init(id: kind.persistentID, size: kind.defaultSize))
    }

    mutating func remove(id: String) {
        entries.removeAll { $0.id == id }
        if OnlyControlModuleKind(persistentID: id)?.isAutoIncluded == true { removedIDs.insert(id) }
    }

    /// `displayedIDs` is the resolved order the user saw. Entries that are not displayed
    /// (unavailable modules) keep their sizes and move to the end, so they are never lost.
    mutating func move(displayedIDs: [String], fromOffsets: IndexSet, toOffset: Int) {
        var order = displayedIDs
        order.moveElements(fromOffsets: fromOffsets, toOffset: toOffset)
        let sizes = Dictionary(entries.map { ($0.id, $0.size) }, uniquingKeysWith: { first, _ in first })
        let displayed = Set(order)
        entries = order.map { id in
            Entry(id: id, size: sizes[id] ?? OnlyControlModuleKind(persistentID: id)?.defaultSize ?? .small)
        } + entries.filter { !displayed.contains($0.id) }
    }

    mutating func resize(id: String, to size: OnlyControlModuleSize, catalog: [OnlyControlCatalogEntry]) {
        guard let kind = OnlyControlModuleKind(persistentID: id), kind.allowedSizes.contains(size) else { return }
        if let index = entries.firstIndex(where: { $0.id == id }) {
            entries[index].size = size
            return
        }
        // Auto-appended modules are not stored yet: store the displayed order first so the
        // module keeps its place, then size it.
        let displayed = resolved(catalog: catalog).map(\.id)
        guard displayed.contains(id) else { return }
        move(displayedIDs: displayed, fromOffsets: [], toOffset: 0)
        if let index = entries.firstIndex(where: { $0.id == id }) { entries[index].size = size }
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
