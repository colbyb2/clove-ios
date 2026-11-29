import Foundation
import GRDB
import XCTest
@testable import Clove

final class LegacyCSVRestoreTests: XCTestCase {

    // MARK: - Exact Your Data Copy

    func testYourDataScreenCopyMatchesSpecification() {
        XCTAssertEqual(YourDataCopy.screenTitle, "Your data")
        XCTAssertEqual(YourDataCopy.backupSectionTitle, "Backup")
        XCTAssertEqual(YourDataCopy.backUpYourDataTitle, "Back up your data")
        XCTAssertEqual(YourDataCopy.restoreFromBackupTitle, "Restore from a backup")
        XCTAssertEqual(
            YourDataCopy.backupSectionFooter,
            "A Clove backup holds everything you've tracked and your settings. Keep it somewhere safe, like Files or iCloud Drive."
        )

        XCTAssertEqual(YourDataCopy.exportSectionTitle, "Export")
        XCTAssertEqual(YourDataCopy.exportCSVTitle, "Export as spreadsheet (CSV)")
        XCTAssertEqual(
            YourDataCopy.exportSectionFooter,
            "A spreadsheet for you or your doctor. It isn't a full backup, so use Back up your data for that."
        )

        XCTAssertEqual(YourDataCopy.legacyCSVRestoreTitle, "Restore from an older CSV export")
        XCTAssertEqual(YourDataCopy.legacyCSVRestoreFooter, "For CSV files from older versions of Clove.")
    }

    // MARK: - Post-Import Backup Nudge State

    func testNudgeCopyMatchesSpecification() {
        XCTAssertEqual(
            PostImportBackupNudgeState.message,
            "Your data is restored. To keep it safe going forward, make a Clove backup now."
        )
        XCTAssertEqual(PostImportBackupNudgeState.backUpNowTitle, "Back up now")
        XCTAssertEqual(PostImportBackupNudgeState.notNowTitle, "Not now")
    }

    func testNudgeAppearsOnlyAfterSuccessfulLegacyCSVImport() {
        var state = PostImportBackupNudgeState()

        // Failed legacy CSV import never shows nudge.
        state.beginImport()
        state.recordOutcome(source: .legacyCSV, succeeded: false)
        XCTAssertFalse(state.isPresented)
        XCTAssertEqual(state.presentationCountForCurrentImport, 0)

        // Successful Clove backup restore never shows nudge.
        state.beginImport()
        state.recordOutcome(source: .cloveBackup, succeeded: true)
        XCTAssertFalse(state.isPresented)
        XCTAssertEqual(state.presentationCountForCurrentImport, 0)

        // Failed Clove backup restore never shows nudge.
        state.beginImport()
        state.recordOutcome(source: .cloveBackup, succeeded: false)
        XCTAssertFalse(state.isPresented)

        // Successful legacy CSV import shows nudge.
        state.beginImport()
        state.recordOutcome(source: .legacyCSV, succeeded: true)
        XCTAssertTrue(state.isPresented)
        XCTAssertEqual(state.presentationCountForCurrentImport, 1)
    }

    func testNudgeShowsOncePerImportAndTriggersBackupFlowOnBackUpNow() {
        var state = PostImportBackupNudgeState()
        state.beginImport()
        state.recordOutcome(source: .legacyCSV, succeeded: true)
        XCTAssertTrue(state.isPresented)

        // Choosing "Back up now" dismisses and triggers the backup flow.
        XCTAssertTrue(state.chooseBackUpNow())
        XCTAssertFalse(state.isPresented)
        XCTAssertTrue(state.didTriggerBackupFlow)

        // Calling chooseBackUpNow again does not trigger a second time.
        XCTAssertFalse(state.chooseBackUpNow())

        // Recording another outcome without a new import does not re-show the nudge.
        state.recordOutcome(source: .legacyCSV, succeeded: true)
        XCTAssertFalse(state.isPresented)
        XCTAssertEqual(state.presentationCountForCurrentImport, 1)

        // Starting a new import allows showing the nudge once for that import.
        state.beginImport()
        state.recordOutcome(source: .legacyCSV, succeeded: true)
        XCTAssertTrue(state.isPresented)
        XCTAssertFalse(state.didTriggerBackupFlow)

        // Choosing "Not now" dismisses without triggering backup.
        state.dismissNotNow()
        XCTAssertFalse(state.isPresented)
        XCTAssertFalse(state.didTriggerBackupFlow)
    }

    // MARK: - Column Summary Classification

    func testColumnSummaryRecognizesStandardAndValidSymptomColumns() {
        let headers = ["Date", "Mood", "Pain Level", "Joint pain", "Fatigue"]
        let rows = [
            ["Mar 1, 2025", "7", "4", "6", "0"],
            ["Mar 2, 2025", "8", "", "", "10"]
        ]

        let summary = CSVImportColumnSummary.classify(headers: headers, rows: rows)

        XCTAssertEqual(summary.importedStandardColumns, ["Date", "Mood", "Pain Level"])
        XCTAssertEqual(summary.symptomColumns, ["Joint pain", "Fatigue"])
        XCTAssertTrue(summary.unrecognizedColumns.isEmpty)
        XCTAssertFalse(summary.hasUnrecognizedColumns)
        XCTAssertNil(summary.unrecognizedColumnsMessage)
    }

    func testColumnSummaryIdentifiesSingleAndMultipleUnrecognizedColumns() {
        let singleSummary = CSVImportColumnSummary.classify(
            headers: ["Date", "Mood", "Steps"],
            rows: [["Mar 1, 2025", "7", "8400"]]
        )
        XCTAssertEqual(singleSummary.unrecognizedColumns, ["Steps"])
        XCTAssertEqual(
            singleSummary.unrecognizedColumnsMessage,
            "1 column wasn't recognized and wasn't imported: Steps."
        )

        let multiSummary = CSVImportColumnSummary.classify(
            headers: ["Date", "Mood", "Joint pain", "Device", "Heart Rate", "Unused Legacy"],
            rows: [
                ["Mar 1, 2025", "7", "5", "iPhone", "72", ""],
                ["Mar 2, 2025", "6", "", "iPhone", "68", ""]
            ]
        )
        XCTAssertEqual(multiSummary.symptomColumns, ["Joint pain"])
        XCTAssertEqual(multiSummary.unrecognizedColumns, ["Device", "Heart Rate", "Unused Legacy"])
        XCTAssertEqual(
            multiSummary.unrecognizedColumnsMessage,
            "3 columns weren't recognized and weren't imported: Device, Heart Rate, Unused Legacy."
        )
    }

    func testColumnSummaryKeepsEmptyExistingTrackedSymptomRecognized() {
        let summary = CSVImportColumnSummary.classify(
            headers: ["Date", "Mood", "Migraine", "Unknown Blank"],
            rows: [["Mar 1, 2025", "7", "", ""]],
            existingSymptomNames: ["Migraine"]
        )

        XCTAssertEqual(summary.symptomColumns, ["Migraine"])
        XCTAssertEqual(summary.unrecognizedColumns, ["Unknown Blank"])
    }

    func testColumnSummaryExcludesBackupOnlyColumnsFromUnrecognizedAndSymptoms() {
        let summary = CSVImportColumnSummary.classify(
            headers: ["Date", "Mood", "Sleep Bedtime", "Cycle Flow"],
            rows: [["Mar 1, 2025", "7", "", ""]]
        )

        XCTAssertEqual(summary.importedStandardColumns, ["Date", "Mood"])
        XCTAssertTrue(summary.symptomColumns.isEmpty)
        XCTAssertTrue(summary.unrecognizedColumns.isEmpty)
    }

    // MARK: - End-to-End Legacy CSV Restore & Recovery Checkpoint

    func testLegacyCSVWithUnrecognizedColumnsStillRestoresAndReportsThem() async throws {
        let database = try TestDatabaseManager()
        let revision = TestRevisionSource()
        let url = try writeCSV("""
            Date,Mood,Pain Level,Joint pain,Steps,Doctor Comment
            "Mar 1, 2025",7,4,6,8500,"Bring to next visit"
            "Mar 2, 2025",5,2,3,6200,"Felt steadier"
            """)

        let manager = DataImportManager(
            databaseManager: database,
            analyticsRevisionSource: revision
        )
        let result = try await manager.performImport(from: url)

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.importedLogsCount, 2)
        XCTAssertEqual(result.createdSymptomsCount, 1)
        XCTAssertEqual(result.unrecognizedColumns, ["Steps", "Doctor Comment"])
        XCTAssertEqual(
            result.columnSummary.unrecognizedColumnsMessage,
            "2 columns weren't recognized and weren't imported: Steps, Doctor Comment."
        )

        let symptomNames = try database.read { db in
            try TrackedSymptom.fetchAll(db).map(\.name)
        }
        XCTAssertEqual(symptomNames, ["Joint pain"], "Unrecognized columns must not become symptoms")

        let logs = try LogsRepo(databaseManager: database).loadLogs()
        XCTAssertEqual(logs.count, 2)
        XCTAssertEqual(logs.first?.symptomRatings.first?.symptomName, "Joint pain")
        XCTAssertEqual(logs.first?.symptomRatings.first?.rating, 6)
    }

    func testLegacyCSVCreatesFullCloveBackupRecoveryCheckpointBeforeDeletingData() async throws {
        let database = try TestDatabaseManager()
        let revision = TestRevisionSource()

        let zone = TimeZone(secondsFromGMT: 0)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let wakeDay = try XCTUnwrap(LocalDayKey.date(from: "2026-09-17", calendar: calendar))
        let sleepPeriod = try SleepPeriod.fromTimes(
            wakeDay: wakeDay,
            bedtimeHour: 22,
            bedtimeMinute: 30,
            wakeHour: 6,
            wakeMinute: 45,
            timeZone: zone
        )
        try database.write { db in
            try DailyLog(
                date: sleepPeriod.wakeTime,
                dayKey: "2026-09-17",
                mood: 8,
                sleep: sleepPeriod
            ).insert(db)
        }

        let csvURL = try writeCSV("""
            Date,Mood,Notes
            "Mar 1, 2025",6,"Older export log"
            """)

        let manager = DataImportManager(
            databaseManager: database,
            analyticsRevisionSource: revision
        )
        let result = try await manager.performImport(from: csvURL)
        XCTAssertTrue(result.success)

        // The recovery checkpoint must be a valid full Clove backup preserving pre-import sleep data.
        let checkpointURL = try XCTUnwrap(manager.recoveryCheckpointURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: checkpointURL.path))
        XCTAssertNoThrow(try CloveArchiveManager.validateArchiveFile(at: checkpointURL))

        let suiteName = "LegacyCSVRestoreTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let archiveManager = CloveArchiveManager(
            databaseManager: database,
            analyticsRevisionSource: revision,
            userDefaults: defaults,
            notificationProvider: { [] },
            notificationRestorer: { _ in }
        )
        _ = try archiveManager.restoreArchive(from: checkpointURL)

        let restoredLog = try database.read { try DailyLog.fetchOne($0) }
        XCTAssertEqual(restoredLog?.mood, 8)
        XCTAssertEqual(restoredLog?.sleep, sleepPeriod)
    }

    // MARK: - Helpers

    private func writeCSV(_ content: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("csv")
        try content.write(to: url, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}
