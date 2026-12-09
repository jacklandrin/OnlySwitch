import Testing
@testable import OnlyControl

struct OnlyControlGridPackerTests {
    private let s = OnlyControlModuleSize.small.span
    private let w = OnlyControlModuleSize.wide.span
    private let l = OnlyControlModuleSize.large.span
    private let b = OnlyControlModuleSize.banner.span

    @Test func defaultGridHasEightColumns() {
        #expect(OnlyControlGridPacker.defaultColumns == 8)
    }

    @Test func emptyInputHasNoRows() {
        #expect(OnlyControlGridPacker.pack([], columns: 8) == .init(placements: [], rowCount: 0))
    }

    @Test func smallsFillARowThenWrap() {
        let result = OnlyControlGridPacker.pack(Array(repeating: s, count: 9), columns: 8)
        #expect(result.placements.count == 9)
        #expect(result.placements[7] == .init(column: 7, row: 0, span: s))
        #expect(result.placements.last == .init(column: 0, row: 1, span: s))
        #expect(result.rowCount == 2)
    }

    @Test func wideThatDoesNotFitWrapsAndALaterSmallBackfills() {
        let result = OnlyControlGridPacker.pack(Array(repeating: s, count: 7) + [w, s], columns: 8)
        #expect(result.placements[7] == .init(column: 0, row: 1, span: w))
        #expect(result.placements[8] == .init(column: 7, row: 0, span: s))
        #expect(result.rowCount == 2)
    }

    @Test func largeSpansTwoRows() {
        let result = OnlyControlGridPacker.pack([l] + Array(repeating: s, count: 13), columns: 8)
        #expect(result.placements[0] == .init(column: 0, row: 0, span: l))
        #expect(result.placements[7] == .init(column: 2, row: 1, span: s))
        #expect(result.placements[13] == .init(column: 0, row: 2, span: s))
        #expect(result.rowCount == 3)
    }

    @Test func spansWiderThanTheGridAreClamped() {
        let result = OnlyControlGridPacker.pack([b], columns: 2)
        #expect(result.placements == [.init(column: 0, row: 0, span: .init(columns: 2, rows: 1))])
        #expect(result.rowCount == 1)
    }

    @Test func nonPositiveColumnCountIsTreatedAsOne() {
        let result = OnlyControlGridPacker.pack([s, w], columns: 0)
        #expect(result.placements == [
            .init(column: 0, row: 0, span: s),
            .init(column: 0, row: 1, span: .init(columns: 1, rows: 1)),
        ])
        #expect(result.rowCount == 2)
    }

    @Test func degenerateSpansAreAtLeastOneCell() {
        let result = OnlyControlGridPacker.pack([.init(columns: 0, rows: 0)], columns: 8)
        #expect(result.placements == [.init(column: 0, row: 0, span: s)])
    }

    @Test func mixedBannerAndLarge() {
        // banner c0-3 r0, large c4-5 r0-1, wide c6-7 r0; the small backfills the first free cell (c0 r1).
        let result = OnlyControlGridPacker.pack([b, l, w, s], columns: 8)
        #expect(result.placements.map { [$0.column, $0.row] } == [[0, 0], [4, 0], [6, 0], [0, 1]])
        #expect(result.rowCount == 2)
    }

    @Test func largeAfterAPartialRowStartsWhereTwoRowsAreFree() {
        // Seven smalls leave c7 r0 free, which is too narrow; the large goes to c0 r1.
        let result = OnlyControlGridPacker.pack(Array(repeating: s, count: 7) + [l], columns: 8)
        #expect(result.placements[7] == .init(column: 0, row: 1, span: l))
        #expect(result.rowCount == 3)
    }

    @Test func placementsAreDeterministic() {
        let spans = [w, s, l, b, s, s, w, l, s]
        #expect(OnlyControlGridPacker.pack(spans, columns: 8) == OnlyControlGridPacker.pack(spans, columns: 8))
    }

    @Test(arguments: [1, 2, 3, 4, 8, 12])
    func placementsNeverOverlapOrOverflow(columns: Int) {
        let spans = [b, l, w, s, s, l, w, b, s, w, l, s, s, s]
        let result = OnlyControlGridPacker.pack(spans, columns: columns)
        #expect(result.placements.count == spans.count)
        var cells = Set<[Int]>()
        for placement in result.placements {
            #expect(placement.column >= 0 && placement.column + placement.span.columns <= columns)
            #expect(placement.row + placement.span.rows <= result.rowCount)
            for row in placement.row..<(placement.row + placement.span.rows) {
                for column in placement.column..<(placement.column + placement.span.columns) {
                    #expect(cells.insert([column, row]).inserted, "Overlap at column \(column), row \(row)")
                }
            }
        }
    }
}
