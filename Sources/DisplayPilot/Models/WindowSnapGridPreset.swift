import Foundation

struct WindowSnapGridPreset: Identifiable, Equatable, Sendable {
    let columns: Int
    let rows: Int
    let column: Int
    let row: Int
    let columnSpan: Int
    let rowSpan: Int

    var id: String {
        "grid-\(columns)x\(rows)-\(column)-\(row)-\(columnSpan)x\(rowSpan)"
    }

    var title: String {
        L10n.format(
            "windows.grid.cell.title",
            "%@ · %@",
            rowTitle,
            columnTitle
        )
    }

    var accessibilityTitle: String {
        L10n.format(
            "windows.grid.cell.accessibility",
            "%@, Raster %d x %d",
            title,
            columns,
            rows
        )
    }

    var preset: WindowSnapPreset {
        WindowSnapPreset(
            id: id,
            name: title,
            normalizedFrame: CodableRect(
                x: Double(column) / Double(columns),
                y: Double(rows - row - rowSpan) / Double(rows),
                width: Double(columnSpan) / Double(columns),
                height: Double(rowSpan) / Double(rows)
            )
        )
        .normalized()
    }

    static let defaultThreeByThree: [WindowSnapGridPreset] = makeGrid(columns: 3, rows: 3)
    static let defaultThreeByThreeAreas: [WindowSnapGridPreset] = [
        WindowSnapGridPreset(columns: 3, rows: 3, column: 0, row: 0, columnSpan: 2, rowSpan: 3),
        WindowSnapGridPreset(columns: 3, rows: 3, column: 1, row: 0, columnSpan: 2, rowSpan: 3),
        WindowSnapGridPreset(columns: 3, rows: 3, column: 0, row: 0, columnSpan: 3, rowSpan: 2),
        WindowSnapGridPreset(columns: 3, rows: 3, column: 0, row: 1, columnSpan: 3, rowSpan: 2),
        WindowSnapGridPreset(columns: 3, rows: 3, column: 0, row: 0, columnSpan: 2, rowSpan: 2),
        WindowSnapGridPreset(columns: 3, rows: 3, column: 1, row: 0, columnSpan: 2, rowSpan: 2),
        WindowSnapGridPreset(columns: 3, rows: 3, column: 0, row: 1, columnSpan: 2, rowSpan: 2),
        WindowSnapGridPreset(columns: 3, rows: 3, column: 1, row: 1, columnSpan: 2, rowSpan: 2)
    ]

    init(
        columns: Int,
        rows: Int,
        column: Int,
        row: Int,
        columnSpan: Int = 1,
        rowSpan: Int = 1
    ) {
        self.columns = max(columns, 1)
        self.rows = max(rows, 1)
        self.columnSpan = min(max(columnSpan, 1), self.columns)
        self.rowSpan = min(max(rowSpan, 1), self.rows)
        self.column = min(max(column, 0), self.columns - self.columnSpan)
        self.row = min(max(row, 0), self.rows - self.rowSpan)
    }

    static func makeGrid(columns: Int, rows: Int) -> [WindowSnapGridPreset] {
        guard columns > 0, rows > 0 else {
            return []
        }

        return (0..<rows).flatMap { row in
            (0..<columns).map { column in
                WindowSnapGridPreset(
                    columns: columns,
                    rows: rows,
                    column: column,
                    row: row
                )
            }
        }
    }

    private var rowTitle: String {
        if rowSpan == rows {
            return L10n.string("windows.grid.row.full", "volle Höhe")
        }

        if rowSpan > 1 {
            return row == 0
                ? L10n.string("windows.grid.row.topTwoThirds", "oben zwei Drittel")
                : L10n.string("windows.grid.row.bottomTwoThirds", "unten zwei Drittel")
        }

        if row == 0 {
            return L10n.string("windows.grid.row.top", "Oben")
        }

        if row == rows - 1 {
            return L10n.string("windows.grid.row.bottom", "Unten")
        }

        return L10n.string("windows.grid.row.middle", "Mitte")
    }

    private var columnTitle: String {
        if columnSpan == columns {
            return L10n.string("windows.grid.column.full", "volle Breite")
        }

        if columnSpan > 1 {
            return column == 0
                ? L10n.string("windows.grid.column.leftTwoThirds", "links zwei Drittel")
                : L10n.string("windows.grid.column.rightTwoThirds", "rechts zwei Drittel")
        }

        if column == 0 {
            return L10n.string("windows.grid.column.left", "links")
        }

        if column == columns - 1 {
            return L10n.string("windows.grid.column.right", "rechts")
        }

        return L10n.string("windows.grid.column.center", "mittig")
    }
}
