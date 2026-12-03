#if DEBUG
import Foundation
import GRDB
import XCTest
@testable import Clove

final class AppClockTests: XCTestCase {
    private var savedOffset: Any?

    override func setUp() {
        super.setUp()
        savedOffset = UserDefaults.standard.object(forKey: AppClock.overrideKey)
        UserDefaults.standard.removeObject(forKey: AppClock.overrideKey)
    }

    override func tearDown() {
        if let savedOffset {
            UserDefaults.standard.set(savedOffset, forKey: AppClock.overrideKey)
        } else {
            UserDefaults.standard.removeObject(forKey: AppClock.overrideKey)
        }
        super.tearDown()
    }

    func testZeroOffsetReturnsRealNow() {
        XCTAssertEqual(AppClock.dayOffset, 0)
        XCTAssertFalse(AppClock.isOverridden)
        XCTAssertLessThan(abs(AppClock.now.timeIntervalSince(Date())), 1)
    }

    func testNegativeOffsetMovesTodayTenCalendarDaysBack() {
        AppClock.dayOffset = -10

        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: AppClock.today(), to: calendar.startOfDay(for: Date())).day
        XCTAssertEqual(days, 10)
        XCTAssertTrue(AppClock.isOverridden)
    }

    func testIsDateInTodayRespectsOverride() {
        let realToday = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: realToday)!

        AppClock.dayOffset = -1
        XCTAssertFalse(AppClock.isDateInToday(realToday))
        XCTAssertTrue(AppClock.isDateInToday(yesterday))

        AppClock.dayOffset = 0
        XCTAssertTrue(AppClock.isDateInToday(realToday))
    }

    func testSettingZeroRemovesTheStoredKey() {
        AppClock.dayOffset = 3
        XCTAssertNotNil(UserDefaults.standard.object(forKey: AppClock.overrideKey))

        AppClock.dayOffset = 0
        XCTAssertNil(UserDefaults.standard.object(forKey: AppClock.overrideKey))
    }

    func testOffsetIsReadFromUserDefaultsEveryTime() {
        UserDefaults.standard.set(4, forKey: AppClock.overrideKey)
        XCTAssertEqual(AppClock.dayOffset, 4)

        UserDefaults.standard.set(-2, forKey: AppClock.overrideKey)
        XCTAssertEqual(AppClock.dayOffset, -2)
    }
}

final class DevInspectorQueriesTests: XCTestCase {
    func testTablesExcludeSQLiteInternalsAndMigrationLog() throws {
        let database = try TestDatabaseManager()

        let names = try DevInspectorQueries(database: database).tables().map(\.name)

        XCTAssertTrue(names.contains("dailyLog"))
        XCTAssertFalse(names.contains("grdb_migrations"))
        XCTAssertFalse(names.contains { $0.hasPrefix("sqlite_") })
        XCTAssertEqual(names, names.sorted())
    }

    func testRowCountsAndNewestFirstRows() throws {
        let database = try makeDatabaseWithTwoLogs()
        let queries = DevInspectorQueries(database: database)

        XCTAssertEqual(try queries.rowCount(in: "dailyLog"), 2)
        let rows = try queries.rows(in: "dailyLog")
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first?.cells.first(where: { $0.name == "dayKey" })?.value, DevCellValue.text("2026-01-02"))
    }

    func testRowLimitIsEnforced() throws {
        let database = try makeDatabaseWithTwoLogs()

        XCTAssertEqual(try DevInspectorQueries(database: database).rows(in: "dailyLog", limit: 1).count, 1)
    }

    func testOverviewAndDailyLogsSummarizeTheData() throws {
        let database = try makeDatabaseWithTwoLogs()
        let queries = DevInspectorQueries(database: database)

        let overview = try queries.overview()
        XCTAssertEqual(overview.loggedDays, 2)
        XCTAssertEqual(overview.firstDayKey, "2026-01-01")
        XCTAssertEqual(overview.lastDayKey, "2026-01-02")
        XCTAssertEqual(overview.activeSymptoms, 0)
        XCTAssertEqual(overview.activeMedications, 0)

        XCTAssertEqual(try queries.dailyLogs().map(\.dayKey), ["2026-01-02", "2026-01-01"])
    }

    func testAppliedMigrationsMatchTheProductionListInOrder() throws {
        let database = try TestDatabaseManager()

        XCTAssertEqual(try DevInspectorQueries(database: database).appliedMigrations(), Migrations.all.map(\.identifier))
    }

    func testCellValueJSONDetectionAndPrettyPrinting() {
        XCTAssertTrue(DevCellValue.text("{\"a\":1}").isJSON)
        XCTAssertTrue(DevCellValue.text("[1,2]").isJSON)
        XCTAssertFalse(DevCellValue.text("plain text").isJSON)
        XCTAssertEqual(DevCellValue.blob(12).displayText, "<12 bytes>")
        XCTAssertEqual(DevCellValue.null.displayText, "NULL")
    }

    func testSnapshotFileNamesAreSanitized() {
        XCTAssertEqual(DevSnapshotStore.sanitizedFileName(for: "before/migration: test"), "before-migration- test")
        XCTAssertEqual(DevSnapshotStore.sanitizedFileName(for: ".."), "snapshot")
        XCTAssertEqual(DevSnapshotStore.sanitizedFileName(for: "  "), "snapshot")
    }

    func testDefaultsValuesAreDescribedByType() {
        XCTAssertEqual(DevDefaultEntry.describe(true).type, "Bool")
        XCTAssertEqual(DevDefaultEntry.describe(NSNumber(value: true)).text, "true")
        XCTAssertEqual(DevDefaultEntry.describe(3).text, "3")
        XCTAssertEqual(DevDefaultEntry.describe(1.5).type, "Double")
        XCTAssertEqual(DevDefaultEntry.describe(Data([1, 2, 3])).text, "3 bytes")
        XCTAssertEqual(DevDefaultEntry.describe(["a", "b"]).type, "Array (2)")
    }

    // MARK: Helpers

    private func makeDatabaseWithTwoLogs() throws -> TestDatabaseManager {
        let database = try TestDatabaseManager()
        try database.write { db in
            try DailyLog(date: Date(timeIntervalSince1970: 1_767_225_600), dayKey: "2026-01-01", mood: 3).insert(db)
            try DailyLog(date: Date(timeIntervalSince1970: 1_767_312_000), dayKey: "2026-01-02", mood: 4).insert(db)
        }
        return database
    }
}
#endif
