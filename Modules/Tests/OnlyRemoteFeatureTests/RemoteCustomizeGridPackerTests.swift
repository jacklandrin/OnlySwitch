import CoreGraphics
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeGridPackerTests {
    private let small = RemoteCustomizeModuleSize.small.span
    private let wide = RemoteCustomizeModuleSize.wide.span
    private let banner = RemoteCustomizeModuleSize.banner.span

    @Test func denseFirstFitFillsHolesInReadingOrder() {
        let result = RemoteCustomizeGridPacker.pack([wide, small, wide, small], columns: 4)
        #expect(result.placements.map { [$0.column, $0.row] } == [[0, 0], [2, 0], [0, 1], [3, 0]])
        #expect(result.rowCount == 2)
    }

    @Test func wideModulesNeverOverflowTheRowEdge() {
        let result = RemoteCustomizeGridPacker.pack([small, small, small, wide], columns: 4)
        #expect(result.placements[3] == .init(column: 0, row: 1, span: wide))
        #expect(result.placements.allSatisfy { $0.column + $0.span.columns <= 4 })
    }

    @Test(arguments: [2, 4, 7, 8])
    func bannerSpansTheWholeRowAtAnyColumnCount(columns: Int) {
        let result = RemoteCustomizeGridPacker.pack([small, banner, small], columns: columns)
        #expect(result.placements[1] == .init(column: 0, row: 1, span: .init(columns: columns, rows: 1)))
        // The small module after the banner backfills the first row.
        #expect(result.placements[2] == .init(column: 1, row: 0, span: small))
        #expect(result.rowCount == 2)
    }

    @Test func wideIsClampedToANarrowerGrid() {
        let result = RemoteCustomizeGridPacker.pack([wide], columns: 1)
        #expect(result.placements == [.init(column: 0, row: 0, span: .init(columns: 1, rows: 1))])
    }

    @Test func emptyInputHasNoRows() {
        #expect(RemoteCustomizeGridPacker.pack([], columns: 4) == .init(placements: [], rowCount: 0))
    }

    @Test(arguments: [
        (343.0, 76.0, 4), (361, 76, 4), (750, 76, 8), (1100, 76, 8),
        (361, 150, 2), (780, 150, 4), (100, 76, 2), (0, 76, 2), (-20, 76, 2),
    ])
    func columnsFollowTheAvailableWidth(width: Double, minimum: Double, expected: Int) {
        #expect(RemoteCustomizeGridPacker.columns(
            forWidth: CGFloat(width), minimumCellSide: CGFloat(minimum), spacing: 12
        ) == expected)
    }

    @Test func nonFiniteWidthFallsBackToTheMinimum() {
        #expect(RemoteCustomizeGridPacker.columns(forWidth: .infinity, minimumCellSide: 76) == RemoteCustomizeGridPacker.minimumColumns)
        #expect(RemoteCustomizeGridPacker.columns(forWidth: .nan, minimumCellSide: 76) == RemoteCustomizeGridPacker.minimumColumns)
    }
}
