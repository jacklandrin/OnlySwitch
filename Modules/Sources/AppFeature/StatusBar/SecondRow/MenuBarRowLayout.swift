struct MenuBarLayoutID: Codable, Hashable, Sendable {
    let bundle: String
    let key: String
}

enum MenuBarRowLayout {
    private struct Slot {
        let index: Int
        let id: MenuBarLayoutID
    }

    // Only persist explicit identifiers or the fact that an app has one extra.
    // AX labels may contain localized or sensitive information and can change.
    private static func slots(_ items: [MenuBarRowItem]) -> [Slot] {
        let candidates = items.enumerated().compactMap { index, item -> Slot? in
            guard !item.bundle.isEmpty else { return nil }
            let key: String
            if item.key.hasPrefix("id:"), item.key.count > 3 {
                key = item.key
            } else if item.isOnlyExtra {
                key = "single"
            } else {
                return nil
            }
            return Slot(index: index, id: MenuBarLayoutID(bundle: item.bundle, key: key))
        }
        let groups = Dictionary(grouping: candidates, by: \.id)
        return candidates.filter { groups[$0.id]?.count == 1 }
    }

    static func ordered(_ items: [MenuBarRowItem], saved: [MenuBarLayoutID]) -> [MenuBarRowItem] {
        guard !saved.isEmpty else { return items }
        let editable = slots(items)
        var available = Dictionary(uniqueKeysWithValues: editable.map { ($0.id, items[$0.index]) })
        let known = saved.compactMap { available.removeValue(forKey: $0) }
        let new = editable.compactMap { available[$0.id] }
        var result = items
        for (slot, item) in zip(editable, known + new) {
            result[slot.index] = item
        }
        return result
    }

    static func canEdit(_ items: [MenuBarRowItem]) -> Bool {
        slots(items).count >= 2
    }

    static func canMove(_ item: MenuBarRowItem, direction: Int, in items: [MenuBarRowItem]) -> Bool {
        movement(item, direction: direction, in: items) != nil
    }

    private static func movement(
        _ item: MenuBarRowItem, direction: Int, in items: [MenuBarRowItem]
    ) -> (MenuBarLayoutID, MenuBarLayoutID)? {
        guard direction == -1 || direction == 1 else { return nil }
        let editable = slots(items)
        guard let from = editable.firstIndex(where: { items[$0.index] == item }),
              editable.indices.contains(from + direction) else { return nil }
        return (editable[from].id, editable[from + direction].id)
    }

    static func move(
        _ item: MenuBarRowItem, direction: Int, in items: [MenuBarRowItem], saved: [MenuBarLayoutID]
    ) -> [MenuBarLayoutID]? {
        let visible = ordered(items, saved: saved)
        guard let (source, target) = movement(item, direction: direction, in: visible) else { return nil }
        // Swap in the full order to keep temporarily absent apps at their saved positions.
        var seen = Set<MenuBarLayoutID>()
        var result = (saved + slots(visible).map(\.id)).filter { seen.insert($0).inserted }
        guard let from = result.firstIndex(of: source), let to = result.firstIndex(of: target) else { return nil }
        result.swapAt(from, to)
        return result
    }
}
