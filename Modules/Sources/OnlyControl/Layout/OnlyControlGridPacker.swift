public struct OnlyControlGridPlacement: Equatable, Sendable {
    public let column: Int
    public let row: Int
    public let span: OnlyControlGridSpan
    public init(column: Int, row: Int, span: OnlyControlGridSpan) { self.column = column; self.row = row; self.span = span }
}

/// Dense first-fit packing in reading order, like Control Center.
public enum OnlyControlGridPacker {
    public static let defaultColumns = 8

    public struct Result: Equatable, Sendable {
        public let placements: [OnlyControlGridPlacement]
        public let rowCount: Int
        public init(placements: [OnlyControlGridPlacement], rowCount: Int) {
            self.placements = placements; self.rowCount = rowCount
        }
    }

    public static func pack(_ spans: [OnlyControlGridSpan], columns requestedColumns: Int) -> Result {
        let columns = max(requestedColumns, 1)
        var occupied: [[Bool]] = []
        var placements: [OnlyControlGridPlacement] = []

        func isFree(_ column: Int, _ row: Int, _ span: OnlyControlGridSpan) -> Bool {
            for r in row..<(row + span.rows) where r < occupied.count {
                for c in column..<(column + span.columns) where occupied[r][c] { return false }
            }
            return true
        }

        for raw in spans {
            let span = OnlyControlGridSpan(columns: min(max(raw.columns, 1), columns), rows: max(raw.rows, 1))
            var row = 0
            placing: while true {
                for column in 0...(columns - span.columns) where isFree(column, row, span) {
                    while occupied.count < row + span.rows { occupied.append(Array(repeating: false, count: columns)) }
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
