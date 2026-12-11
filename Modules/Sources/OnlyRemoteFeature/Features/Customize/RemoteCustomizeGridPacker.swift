import CoreGraphics

struct RemoteCustomizeGridPlacement: Equatable, Sendable {
    let column: Int
    let row: Int
    let span: RemoteCustomizeGridSpan
}

/// Dense first-fit packing in reading order, like Control Center (ported from `OnlyControlGridPacker`).
enum RemoteCustomizeGridPacker {
    static let minimumColumns = 2
    static let maximumColumns = 8
    static let spacing: CGFloat = 12

    struct Result: Equatable, Sendable {
        let placements: [RemoteCustomizeGridPlacement]
        let rowCount: Int
    }

    /// How many square cells of at least `minimumCellSide` fit, clamped to `minimumColumns...maximumColumns`.
    static func columns(
        forWidth width: CGFloat,
        minimumCellSide: CGFloat,
        spacing: CGFloat = RemoteCustomizeGridPacker.spacing
    ) -> Int {
        guard width.isFinite, width > 0, minimumCellSide > 0 else { return minimumColumns }
        let fitting = Int(((width + spacing) / (minimumCellSide + spacing)).rounded(.down))
        return min(max(fitting, minimumColumns), maximumColumns)
    }

    static func pack(_ spans: [RemoteCustomizeGridSpan], columns requestedColumns: Int) -> Result {
        let columns = max(requestedColumns, 1)
        var occupied: [[Bool]] = []
        var placements: [RemoteCustomizeGridPlacement] = []

        func isFree(_ column: Int, _ row: Int, _ span: RemoteCustomizeGridSpan) -> Bool {
            for r in row..<(row + span.rows) where r < occupied.count {
                for c in column..<(column + span.columns) where occupied[r][c] { return false }
            }
            return true
        }

        for raw in spans {
            let span = RemoteCustomizeGridSpan(columns: min(max(raw.columns, 1), columns), rows: max(raw.rows, 1))
            var row = 0
            placing: while true {
                for column in 0...(columns - span.columns) where isFree(column, row, span) {
                    while occupied.count < row + span.rows {
                        occupied.append(Array(repeating: false, count: columns))
                    }
                    for r in row..<(row + span.rows) {
                        for c in column..<(column + span.columns) { occupied[r][c] = true }
                    }
                    placements.append(.init(column: column, row: row, span: span))
                    break placing
                }
                row += 1
            }
        }
        return Result(placements: placements, rowCount: occupied.count)
    }
}
