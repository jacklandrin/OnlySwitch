import RemoteCore

/// One lazy row of the tab: an area header, a device header, as many cards as there are columns, or devices with
/// one card each side by side.
enum RemoteHomeAssistantListRow: Equatable, Identifiable {
    case area(RemoteHomeAssistantSection)
    case device(area: String?, title: String)
    /// `isSeparated` sets cards without a device apart from those of the device above them.
    case cards([RemoteHomeAssistantEntity], isSeparated: Bool)
    /// As many as there are columns, each with its title. Most devices have one entity; a row for each would leave
    /// half of a wide page empty.
    case devices([RemoteHomeAssistantGroup])

    var id: String {
        switch self {
        case let .area(section): "area\u{0}\(section.title.map { "\u{0}\($0)" } ?? "")"
        case let .device(area, title): "device\u{0}\(area ?? "")\u{0}\(title)"
        case let .cards(entities, _): "card\u{0}\(entities.first?.id ?? "")"
        case let .devices(groups): "devices\u{0}\(groups.first?.entities.first?.id ?? "")"
        }
    }

    static func rows(_ sections: [RemoteHomeAssistantSection], columns: Int) -> [Self] {
        sections.flatMap { section -> [Self] in
            var rows: [Self] = [.area(section)]
            guard section.isCollapsed == false else { return rows }
            var index = 0
            while index < section.groups.count {
                let side = section.groups[index...].prefix(columns).prefix { $0.title != nil && $0.entities.count == 1 }
                if side.count > 1 {
                    rows.append(.devices(Array(side)))
                    index += side.count
                    continue
                }
                let group = section.groups[index]
                if let title = group.title { rows.append(.device(area: section.title, title: title)) }
                for start in stride(from: 0, to: group.entities.count, by: columns) {
                    let cards = Array(group.entities[start..<min(start + columns, group.entities.count)])
                    rows.append(.cards(cards, isSeparated: group.title == nil && index > 0 && start == 0))
                }
                index += 1
            }
            return rows
        }
    }
}
