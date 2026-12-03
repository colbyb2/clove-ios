#if DEBUG
import Foundation
import GRDB

// MARK: - Models

struct DevTableSummary: Identifiable, Equatable {
    let name: String
    let rowCount: Int

    var id: String { name }
}

struct DevInspectorOverview: Equatable {
    var loggedDays: Int
    var firstDayKey: String?
    var lastDayKey: String?
    var activeSymptoms: Int
    var activeMedications: Int
}

/// One column of one row, read as SQLite stored it.
enum DevCellValue: Equatable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Int)

    /// Text for display. JSON strings come back pretty-printed.
    var displayText: String {
        switch self {
        case .null: "NULL"
        case .integer(let value): "\(value)"
        case .real(let value): "\(value)"
        case .text(let value): DevJSON.prettyPrinted(value) ?? value
        case .blob(let count): "<\(count) bytes>"
        }
    }

    /// True when the text is a JSON object or array, which the browser collapses when long.
    var isJSON: Bool {
        guard case .text(let value) = self else { return false }
        return DevJSON.prettyPrinted(value) != nil
    }
}

struct DevCell: Identifiable, Equatable {
    let name: String
    let value: DevCellValue

    var id: String { name }
}

struct DevTableRow: Identifiable, Equatable {
    let id: Int
    let cells: [DevCell]
}

// MARK: - Queries

/// Read-only queries behind the Inspector screens. Takes a `DatabaseManaging`, so tests can
/// run it against `TestDatabaseManager`.
struct DevInspectorQueries {
    /// Rows shown per table. The table browser shows the total count separately.
    static let rowLimit = 200

    let database: DatabaseManaging

    // MARK: Tables

    /// Every user table except GRDB's migration log, sorted by name.
    func tables() throws -> [DevTableSummary] {
        try database.read { db in
            let names = try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type = 'table' AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\' AND name != 'grdb_migrations'
                ORDER BY name
                """)
            return try names.map { name in
                DevTableSummary(name: name, rowCount: try Self.count(in: name, db: db))
            }
        }
    }

    func rowCount(in table: String) throws -> Int {
        try database.read { db in try Self.count(in: table, db: db) }
    }

    /// Newest rows first, up to `rowLimit`. Falls back to unordered reads for tables without a rowid.
    func rows(in table: String, limit: Int = DevInspectorQueries.rowLimit) throws -> [DevTableRow] {
        try database.read { db in
            let rows: [Row]
            do {
                rows = try Row.fetchAll(db, sql: "SELECT * FROM \(Self.quoted(table)) ORDER BY rowid DESC LIMIT \(limit)")
            } catch {
                rows = try Row.fetchAll(db, sql: "SELECT * FROM \(Self.quoted(table)) LIMIT \(limit)")
            }
            return rows.enumerated().map { index, row in
                var cells: [DevCell] = []
                for (column, value) in row {
                    cells.append(DevCell(name: column, value: Self.cellValue(value)))
                }
                return DevTableRow(id: index, cells: cells)
            }
        }
    }

    // MARK: Overview

    func overview() throws -> DevInspectorOverview {
        try database.read { db in
            DevInspectorOverview(
                loggedDays: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM dailyLog") ?? 0,
                firstDayKey: try String.fetchOne(db, sql: "SELECT MIN(dayKey) FROM dailyLog"),
                lastDayKey: try String.fetchOne(db, sql: "SELECT MAX(dayKey) FROM dailyLog"),
                activeSymptoms: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM trackedSymptom WHERE isActive = 1") ?? 0,
                activeMedications: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM trackedMedication WHERE isActive = 1") ?? 0
            )
        }
    }

    // MARK: Logs & migrations

    /// Daily logs, newest day first.
    func dailyLogs() throws -> [DailyLog] {
        try database.read { db in
            try DailyLog.order(Column("dayKey").desc).fetchAll(db)
        }
    }

    /// Applied GRDB migration identifiers, in the order they ran.
    func appliedMigrations() throws -> [String] {
        try database.read { db in
            guard try db.tableExists("grdb_migrations") else { return [] }
            return try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid")
        }
    }

    // MARK: File

    /// Where `DatabaseManager` keeps the database. Mirrors its private `dbPath`.
    static var databaseFileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("clove.sqlite")
    }

    /// Bytes on disk for the database file plus any SQLite journal or WAL files beside it.
    static func databaseFootprint(at url: URL = databaseFileURL) -> Int64 {
        ["", "-wal", "-shm"].reduce(into: Int64(0)) { total, suffix in
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path + suffix)
            total += (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        }
    }

    // MARK: Helpers

    private static func count(in table: String, db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(quoted(table))") ?? 0
    }

    /// Table names come from `sqlite_master`, but quote them anyway so odd names still work.
    static func quoted(_ identifier: String) -> String {
        "\"" + identifier.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func cellValue(_ value: DatabaseValue) -> DevCellValue {
        switch value.storage {
        case .null: .null
        case .int64(let integer): .integer(integer)
        case .double(let real): .real(real)
        case .string(let text): .text(text)
        case .blob(let data): .blob(data.count)
        }
    }
}

// MARK: - JSON

enum DevJSON {
    /// Pretty-printed text when `string` is a JSON object or array, otherwise `nil`.
    static func prettyPrinted(_ string: String) -> String? {
        guard let first = string.first, first == "{" || first == "[",
              let data = string.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: pretty, encoding: .utf8) else { return nil }
        return text
    }
}
#endif
