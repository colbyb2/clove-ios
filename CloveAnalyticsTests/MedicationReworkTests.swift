import Foundation
import GRDB
import SwiftUI
import XCTest
@testable import Clove

/// Medication stop/resume, backup compatibility, and the Today history-loss fix.
final class MedicationReworkTests: XCTestCase {
    func testActiveStateMigrationLeavesExistingMedicationsAndLogsUntouched() throws {
        let cutoff = try XCTUnwrap(Migrations.all.firstIndex { $0.identifier == "trackedMedicationIsActive_112926" })
        let prior = Array(Migrations.all.prefix(cutoff))
        XCTAssertEqual(prior.last?.identifier, "sleepTracking_112426")
        XCTAssertEqual(Migrations.all[cutoff].identifier, "trackedMedicationIsActive_112926")

        let database = try TestDatabaseManager(migrations: prior)
        let past = AnalyticsTestDates.date(2024, 5, 2)
        try database.write { db in
            try db.execute(
                sql: """
                INSERT INTO trackedMedication (id, name, dosage, instructions, isAsNeeded)
                VALUES (4, 'Lisinopril', '10 mg', 'Morning', 0),
                       (5, 'Ibuprofen', '200 mg', '', 1)
                """
            )
            try DailyLog(
                id: 9,
                date: past,
                mood: 6,
                medicationAdherence: [
                    MedicationAdherence(
                        medicationId: 4,
                        medicationName: "Lisinopril",
                        wasTaken: true,
                        notes: "with breakfast"
                    )
                ],
                notes: "Keep this"
            ).insert(db)
        }

        let beforeMeds = try medicationRows(in: database)
        let beforeLog = try logSnapshot(in: database)

        try database.migrate(Migrations.all)

        let column = try activeColumn(in: database)
        XCTAssertEqual(column.notNull, 1)
        XCTAssertEqual(column.defaultValue, "1")

        let afterMeds = try medicationRows(in: database)
        XCTAssertEqual(afterMeds.map(\.id), beforeMeds.map(\.id))
        XCTAssertEqual(afterMeds.map(\.name), beforeMeds.map(\.name))
        XCTAssertEqual(afterMeds.map(\.dosage), beforeMeds.map(\.dosage))
        XCTAssertEqual(afterMeds.map(\.instructions), beforeMeds.map(\.instructions))
        XCTAssertEqual(afterMeds.map(\.isAsNeeded), beforeMeds.map(\.isAsNeeded))
        let activeFlags = try database.read { db in
            try Int64.fetchAll(db, sql: "SELECT isActive FROM trackedMedication ORDER BY id")
        }
        XCTAssertEqual(activeFlags, [1, 1])

        let decoded = try database.read { try TrackedMedication.order(Column("id")).fetchAll($0) }
        XCTAssertEqual(decoded.map(\.name), ["Lisinopril", "Ibuprofen"])
        XCTAssertTrue(decoded.allSatisfy(\.isActive))
        XCTAssertEqual(try logSnapshot(in: database), beforeLog)
    }

    func testUpgradeFromMedicationTableDecodesRowsThatHaveNoActiveColumn() throws {
        let index = try XCTUnwrap(Migrations.all.firstIndex { $0.identifier == "medicationTracking_123024" })
        let database = try TestDatabaseManager(migrations: Array(Migrations.all.prefix(index + 1)))
        try database.write { db in
            try db.execute(
                sql: """
                INSERT INTO trackedMedication (name, dosage, instructions, isAsNeeded)
                VALUES ('Aspirin', '81 mg', 'Morning', 0)
                """
            )
        }

        try database.migrate(Migrations.all)

        let medication = try XCTUnwrap(database.read { try TrackedMedication.fetchOne($0) })
        XCTAssertEqual(medication.name, "Aspirin")
        XCTAssertEqual(medication.dosage, "81 mg")
        XCTAssertEqual(medication.instructions, "Morning")
        XCTAssertFalse(medication.isAsNeeded)
        XCTAssertTrue(medication.isActive)
    }

    func testStopResumeAndDeleteKeepPastLogs() throws {
        let database = try TestDatabaseManager()
        let revisions = TestRevisionSource()
        let repo = MedicationRepository(databaseManager: database, analyticsRevisionSource: revisions)
        let logs = LogsRepo(databaseManager: database, analyticsRevisionSource: revisions)
        XCTAssertTrue(repo.saveMedicationWithHistory(
            TrackedMedication(name: "Lisinopril", dosage: "10 mg", instructions: "Morning"),
            changeType: "added",
            newValue: "Lisinopril"
        ))
        let id = try XCTUnwrap(repo.getTrackedMedications().first?.id)
        let past = Calendar.current.date(byAdding: .day, value: -15, to: Date())!
        try logs.persistLog(DailyLog(
            date: past,
            medicationAdherence: [
                MedicationAdherence(medicationId: id, medicationName: "Lisinopril", wasTaken: true, notes: "with breakfast"),
                MedicationAdherence(medicationId: -1, medicationName: "Tylenol", wasTaken: true, isAsNeeded: true)
            ]
        ))
        let originalJSON = try logSnapshot(in: database).adherenceJSON

        XCTAssertTrue(repo.stopTracking(id: id))
        XCTAssertTrue(repo.getTrackedMedications().isEmpty)
        XCTAssertEqual(repo.getStoppedMedications().map(\.id), [id])
        XCTAssertEqual(repo.getMedication(id: id)?.isActive, false)
        XCTAssertEqual(try logSnapshot(in: database).adherenceJSON, originalJSON)
        XCTAssertTrue(repo.stopTracking(id: id), "Stopping an already stopped medication is a no-op")

        XCTAssertTrue(repo.resumeTracking(id: id))
        XCTAssertEqual(repo.getTrackedMedications().map(\.id), [id])
        XCTAssertTrue(repo.getStoppedMedications().isEmpty)
        XCTAssertEqual(repo.getMedication(id: id)?.isActive, true)
        XCTAssertEqual(repo.getMedication(id: id)?.dosage, "10 mg")
        XCTAssertEqual(
            Set(repo.getMedicationHistory(for: id).map(\.changeType)),
            ["added", "stopped", "resumed"]
        )
        XCTAssertEqual(try logSnapshot(in: database).adherenceJSON, originalJSON)

        XCTAssertTrue(repo.deleteMedication(id: id))
        XCTAssertNil(repo.getMedication(id: id))
        XCTAssertTrue(repo.getTrackedMedications().isEmpty)
        XCTAssertTrue(repo.getStoppedMedications().isEmpty)
        XCTAssertTrue(repo.getMedicationHistory(for: id).map(\.changeType).contains("removed"))
        XCTAssertEqual(try logSnapshot(in: database).adherenceJSON, originalJSON)
        XCTAssertFalse(repo.stopTracking(id: id))
        XCTAssertFalse(repo.resumeTracking(id: id))
        XCTAssertFalse(repo.deleteMedication(id: id))
    }

    func testBackupRoundTripPreservesIsActiveAndRestoresMissingFlagAsActive() throws {
        XCTAssertEqual(CloveArchiveManager.currentSchemaVersion, 2)
        let database = try TestDatabaseManager()
        let suiteName = "MedicationReworkTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let repo = MedicationRepository(databaseManager: database, analyticsRevisionSource: TestRevisionSource())
        XCTAssertNotNil(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Lisinopril", dosage: "10 mg"),
            changeType: "added",
            newValue: "Lisinopril"
        ))
        let stoppedID = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Ibuprofen", dosage: "200 mg", isAsNeeded: true),
            changeType: "added",
            newValue: "Ibuprofen"
        ))
        XCTAssertTrue(repo.stopTracking(id: stoppedID))

        let manager = CloveArchiveManager(
            databaseManager: database,
            analyticsRevisionSource: TestRevisionSource(),
            userDefaults: defaults,
            notificationProvider: { [] },
            notificationRestorer: { _ in }
        )
        let archiveURL = try manager.createArchiveFile()
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: archiveURL)) as? [String: Any]
        )
        let payload = try XCTUnwrap(object["payload"] as? [String: Any])
        let medications = try XCTUnwrap(payload["trackedMedications"] as? [[String: Any]])
        let lisinopril = try XCTUnwrap(medications.first { $0["name"] as? String == "Lisinopril" })
        let ibuprofen = try XCTUnwrap(medications.first { $0["name"] as? String == "Ibuprofen" })
        XCTAssertNil(lisinopril["isActive"], "Active medications omit isActive so older backups still checksum")
        XCTAssertEqual(ibuprofen["isActive"] as? Bool, false)

        let restored = try manager.restoreArchive(from: archiveURL)
        XCTAssertEqual(restored.medicationCount, 2)
        let rows = try database.read { try TrackedMedication.order(Column("name")).fetchAll($0) }
        XCTAssertEqual(rows.map(\.name), ["Ibuprofen", "Lisinopril"])
        XCTAssertEqual(rows.map(\.isActive), [false, true])
        XCTAssertEqual(rows.first { $0.name == "Ibuprofen" }?.isAsNeeded, true)
        XCTAssertEqual(rows.first { $0.name == "Lisinopril" }?.dosage, "10 mg")
        XCTAssertNil(lisinopril["sortOrder"], "The first medication keeps the default order and omits the key")
        XCTAssertEqual(ibuprofen["sortOrder"] as? Int, 1)
        XCTAssertEqual(rows.first { $0.name == "Lisinopril" }?.sortOrder, 0)
        XCTAssertEqual(rows.first { $0.name == "Ibuprofen" }?.sortOrder, 1)
    }

    func testSortOrderMigrationBackfillsTheExistingDisplayOrder() throws {
        let activeIndex = try XCTUnwrap(Migrations.all.firstIndex { $0.identifier == "trackedMedicationIsActive_112926" })
        let sortIndex = try XCTUnwrap(Migrations.all.firstIndex { $0.identifier == "trackedMedicationSortOrder_112926" })
        XCTAssertEqual(sortIndex, activeIndex + 1)
        XCTAssertEqual(Migrations.all[activeIndex - 1].identifier, "sleepTracking_112426")

        let database = try TestDatabaseManager(migrations: Array(Migrations.all.prefix(activeIndex)))
        let day = AnalyticsTestDates.date(2024, 7, 4)
        try database.write { db in
            try db.execute(
                sql: """
                INSERT INTO trackedMedication (id, name, dosage, instructions, isAsNeeded)
                VALUES (9, 'Zinc', '10 mg', '', 0),
                       (2, 'Aspirin', '81 mg', 'Morning', 0),
                       (5, 'Ibuprofen', '200 mg', '', 1)
                """
            )
            try DailyLog(date: day, mood: 3, notes: "leave me").insert(db)
        }
        let beforeLog = try logSnapshot(in: database)
        let beforeNames = try database.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM trackedMedication ORDER BY id")
        }

        try database.migrate(Migrations.all)

        let rows = try database.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT id, sortOrder, isActive FROM trackedMedication ORDER BY sortOrder ASC, id ASC"
            )
        }
        let ids: [Int64] = rows.map { row in
            let id: Int64 = row["id"]
            return id
        }
        let orders: [Int64] = rows.map { row in
            let order: Int64 = row["sortOrder"]
            return order
        }
        let active: [Int64] = rows.map { row in
            let flag: Int64 = row["isActive"]
            return flag
        }
        XCTAssertEqual(ids, [2, 5, 9])
        XCTAssertEqual(orders, [0, 1, 2])
        XCTAssertEqual(active, [1, 1, 1])
        XCTAssertEqual(
            try database.read { try String.fetchAll($0, sql: "SELECT name FROM trackedMedication ORDER BY id") },
            beforeNames
        )
        XCTAssertEqual(try logSnapshot(in: database), beforeLog)
    }

    func testReorderPersistsAndNewMedicationsGoLast() throws {
        let database = try TestDatabaseManager()
        let revisions = TestRevisionSource()
        let repo = MedicationRepository(databaseManager: database, analyticsRevisionSource: revisions)
        let aspirin = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Aspirin"),
            changeType: "added",
            newValue: "Aspirin"
        ))
        let beta = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Beta"),
            changeType: "added",
            newValue: "Beta"
        ))
        let calcium = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Calcium"),
            changeType: "added",
            newValue: "Calcium"
        ))
        XCTAssertEqual(try repo.loadTrackedMedications().compactMap(\.id), [aspirin, beta, calcium])

        try repo.reorderMedications([calcium, aspirin, beta])
        let reloaded = MedicationRepository(databaseManager: database, analyticsRevisionSource: TestRevisionSource())
        XCTAssertEqual(try reloaded.loadTrackedMedications().compactMap(\.id), [calcium, aspirin, beta])

        let zinc = try XCTUnwrap(reloaded.insertMedicationWithHistory(
            TrackedMedication(name: "Zinc"),
            changeType: "added",
            newValue: "Zinc"
        ))
        XCTAssertEqual(try reloaded.loadTrackedMedications().compactMap(\.id), [calcium, aspirin, beta, zinc])
    }

    func testSortOrderBackupRoundTripAndMissingKeyKeepsIdOrder() throws {
        let database = try TestDatabaseManager()
        let revisions = TestRevisionSource()
        let repo = MedicationRepository(databaseManager: database, analyticsRevisionSource: revisions)
        _ = repo.insertMedicationWithHistory(TrackedMedication(name: "Alpha"), changeType: "added", newValue: "Alpha")
        _ = repo.insertMedicationWithHistory(TrackedMedication(name: "Beta"), changeType: "added", newValue: "Beta")
        let ids = try repo.loadTrackedMedications().compactMap(\.id)
        try repo.reorderMedications([ids[1], ids[0]])

        let suite = "MedicationSortOrder-\(UUID().uuidString)"
        let archiveDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { archiveDefaults.removePersistentDomain(forName: suite) }
        let manager = CloveArchiveManager(
            databaseManager: database,
            analyticsRevisionSource: TestRevisionSource(),
            userDefaults: archiveDefaults,
            notificationProvider: { [] },
            notificationRestorer: { _ in }
        )

        let archiveURL = try manager.createArchiveFile()
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        let medications = try medicationObjects(in: archiveURL)
        let beta = try XCTUnwrap(medications.first { $0["name"] as? String == "Beta" })
        let alpha = try XCTUnwrap(medications.first { $0["name"] as? String == "Alpha" })
        XCTAssertNil(beta["sortOrder"])
        XCTAssertEqual(alpha["sortOrder"] as? Int, 1)

        _ = try manager.restoreArchive(from: archiveURL)
        XCTAssertEqual(try repo.loadTrackedMedications().map(\.name), ["Beta", "Alpha"])

        try database.write { db in
            try db.execute(sql: "UPDATE trackedMedication SET sortOrder = 0")
        }
        let legacyURL = try manager.createArchiveFile()
        defer { try? FileManager.default.removeItem(at: legacyURL) }
        let legacyMedications = try medicationObjects(in: legacyURL)
        XCTAssertFalse(legacyMedications.isEmpty)
        XCTAssertTrue(legacyMedications.allSatisfy { $0["sortOrder"] == nil })

        _ = try manager.restoreArchive(from: legacyURL)
        XCTAssertEqual(try repo.loadTrackedMedications().map(\.name), ["Alpha", "Beta"])
        XCTAssertEqual(try repo.loadTrackedMedications().map(\.sortOrder), [0, 0])
    }

    private func medicationObjects(in archiveURL: URL) throws -> [[String: Any]] {
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: archiveURL)) as? [String: Any]
        )
        let payload = try XCTUnwrap(object["payload"] as? [String: Any])
        return try XCTUnwrap(payload["trackedMedications"] as? [[String: Any]])
    }

    private struct MedicationRow {
        var id: Int64
        var name: String
        var dosage: String
        var instructions: String
        var isAsNeeded: Int64
    }

    private struct LogSnapshot: Equatable {
        var count: Int
        var adherenceJSON: String?
        var notes: String?
        var mood: Int64?
    }

    private func medicationRows(in database: TestDatabaseManager) throws -> [MedicationRow] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT id, name, dosage, instructions, isAsNeeded
                FROM trackedMedication
                ORDER BY id
                """).map { row in
                    MedicationRow(
                        id: row["id"],
                        name: row["name"],
                        dosage: row["dosage"],
                        instructions: row["instructions"],
                        isAsNeeded: row["isAsNeeded"]
                    )
                }
        }
    }

    private func activeColumn(in database: TestDatabaseManager) throws -> (notNull: Int64, defaultValue: String?) {
        try database.read { db in
            let rows = try Row.fetchAll(db, sql: "PRAGMA table_info(trackedMedication)")
            let column = try XCTUnwrap(rows.first { row in
                let name: String = row["name"]
                return name == "isActive"
            })
            let notNull: Int64 = column["notnull"]
            let defaultValue: String? = column["dflt_value"]
            return (notNull, defaultValue)
        }
    }

    private func logSnapshot(in database: TestDatabaseManager) throws -> LogSnapshot {
        try database.read { db in
            LogSnapshot(
                count: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM dailyLog") ?? 0,
                adherenceJSON: try String.fetchOne(db, sql: "SELECT medicationAdherenceJSON FROM dailyLog ORDER BY id LIMIT 1"),
                notes: try String.fetchOne(db, sql: "SELECT notes FROM dailyLog ORDER BY id LIMIT 1"),
                mood: try Int64.fetchOne(db, sql: "SELECT mood FROM dailyLog ORDER BY id LIMIT 1")
            )
        }
    }
}

@MainActor
final class MedicationTodayLogTests: XCTestCase {
    func testJustTodayEntryBecomesOneDailyMedication() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        harness.viewModel.load()

        XCTAssertEqual(
            harness.viewModel.addMedication(name: "Ibuprofen", dosage: "200 mg", schedule: .justToday),
            .loggedForThisDay
        )
        XCTAssertEqual(harness.viewModel.justTodayMedicationEntries.map(\.medicationId), [-1])
        XCTAssertEqual(harness.viewModel.justTodayMedicationEntries.first?.wasTaken, true)
        XCTAssertTrue(harness.repo.getTrackedMedications().isEmpty)

        XCTAssertEqual(harness.viewModel.makeJustTodayMedicationDaily(name: "Ibuprofen"), .saved)

        let entries = harness.viewModel.logData.medicationAdherence
        XCTAssertEqual(entries.count, 1)
        let entry = try XCTUnwrap(entries.first)
        XCTAssertNotEqual(entry.medicationId, MedicationAdherence.oneTimeMedicationID)
        XCTAssertEqual(entry.medicationName, "Ibuprofen")
        XCTAssertTrue(entry.wasTaken)
        XCTAssertFalse(entry.isAsNeeded)
        XCTAssertEqual(entry.dosage, "200 mg")
        let tracked = harness.repo.getTrackedMedications()
        XCTAssertEqual(tracked.count, 1)
        XCTAssertEqual(tracked.first?.id, entry.medicationId)
        XCTAssertEqual(tracked.first?.dosage, "200 mg")
        XCTAssertFalse(tracked.first?.isAsNeeded ?? true)
        XCTAssertEqual(harness.repo.getMedicationHistory(for: entry.medicationId).map(\.changeType), ["added"])
        XCTAssertTrue(harness.viewModel.justTodayMedicationEntries.isEmpty)
        XCTAssertEqual(harness.viewModel.dailyMedicationEntries.map(\.medicationId), [entry.medicationId])
    }

    func testAddingAPausedNameOffersResumeInsteadOfADuplicate() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        harness.viewModel.load()

        XCTAssertEqual(
            harness.viewModel.addMedication(name: "Ibuprofen", dosage: "200 mg", schedule: .everyDay),
            .saved
        )
        let id = try XCTUnwrap(harness.repo.getTrackedMedications().first?.id)
        XCTAssertTrue(harness.repo.stopTracking(id: id))

        XCTAssertEqual(
            harness.viewModel.addMedication(name: " ibuprofen ", dosage: "400 mg", schedule: .asNeeded),
            .offerResume(id: id, name: "Ibuprofen")
        )
        XCTAssertEqual(try harness.database.read { try TrackedMedication.fetchCount($0) }, 1)

        XCTAssertTrue(harness.viewModel.confirmResume(id: id, dosage: "400 mg", asNeeded: true))
        XCTAssertEqual(try harness.database.read { try TrackedMedication.fetchCount($0) }, 1)
        let medication = try XCTUnwrap(harness.repo.getMedication(id: id))
        XCTAssertTrue(medication.isActive)
        XCTAssertTrue(medication.isAsNeeded)
        XCTAssertEqual(medication.dosage, "400 mg")
        XCTAssertTrue(harness.repo.getStoppedMedications().isEmpty)
        XCTAssertEqual(harness.viewModel.asNeededMedicationEntries.map(\.medicationId), [id])
        XCTAssertTrue(harness.viewModel.dailyMedicationEntries.isEmpty)
    }

    func testPromotingAJustTodayMatchForAPausedMedicationRepointsTheSameEntry() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        let id = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Ibuprofen", dosage: "200 mg"),
            changeType: "added",
            newValue: "Ibuprofen"
        ))
        XCTAssertTrue(harness.repo.stopTracking(id: id))
        harness.viewModel.load()
        XCTAssertEqual(
            harness.viewModel.addMedication(name: "Ibuprofen", dosage: "200 mg", schedule: .justToday),
            .loggedForThisDay
        )

        XCTAssertEqual(
            harness.viewModel.makeJustTodayMedicationDaily(name: "Ibuprofen"),
            .offerResume(id: id, name: "Ibuprofen")
        )
        XCTAssertEqual(harness.viewModel.logData.medicationAdherence.map(\.medicationId), [-1])
        XCTAssertTrue(harness.viewModel.confirmResume(id: id, dosage: "200 mg", asNeeded: false))

        XCTAssertEqual(harness.viewModel.logData.medicationAdherence.count, 1)
        let entry = try XCTUnwrap(harness.viewModel.logData.medicationAdherence.first)
        XCTAssertEqual(entry.medicationId, id)
        XCTAssertTrue(entry.wasTaken)
        XCTAssertFalse(entry.isAsNeeded)
        XCTAssertEqual(try harness.database.read { try TrackedMedication.fetchCount($0) }, 1)
        XCTAssertEqual(harness.repo.getMedication(id: id)?.isActive, true)
    }

    func testDuplicateActiveNameIsRejected() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        harness.viewModel.load()
        XCTAssertEqual(
            harness.viewModel.addMedication(name: "Ibuprofen", dosage: "", schedule: .everyDay),
            .saved
        )
        XCTAssertEqual(
            harness.viewModel.addMedication(name: "IBUPROFEN", dosage: "1", schedule: .everyDay),
            .alreadyTracking("Ibuprofen")
        )
        XCTAssertEqual(harness.repo.getTrackedMedications().count, 1)
    }

    func testResavingAPastDayKeepsAdherenceAfterTheMedicationIsStopped() throws {
        try assertPastDaySurvives { repo, id in
            XCTAssertTrue(repo.stopTracking(id: id))
        }
    }

    func testResavingAPastDayKeepsAdherenceAfterTheMedicationIsDeleted() throws {
        try assertPastDaySurvives { repo, id in
            XCTAssertTrue(repo.deleteMedication(id: id))
        }
    }

    func testTodayHidesAStoppedMedicationWithoutErasingItsEntry() throws {
        let harness = try makeHarness()
        let id = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Lisinopril", dosage: "10 mg"),
            changeType: "added",
            newValue: "Lisinopril"
        ))
        let original = [
            MedicationAdherence(medicationId: id, medicationName: "Lisinopril", wasTaken: true, notes: "with breakfast"),
            MedicationAdherence(medicationId: -1, medicationName: "Tylenol", wasTaken: true, isAsNeeded: true, dosage: "500 mg")
        ]
        try harness.logs.persistLog(DailyLog(date: Date(), medicationAdherence: original))
        XCTAssertTrue(harness.repo.stopTracking(id: id))

        harness.viewModel.settings.trackMeds = true
        harness.viewModel.load()

        XCTAssertTrue(harness.viewModel.dailyMedicationEntries.isEmpty)
        XCTAssertEqual(harness.viewModel.justTodayMedicationEntries.map(\.medicationName), ["Tylenol"])
        XCTAssertEqual(harness.viewModel.logData.medicationAdherence, original)
        harness.viewModel.saveLog(showFeedback: false)
        let stored = try XCTUnwrap(try harness.logs.loadLog(for: Date()))
        XCTAssertEqual(stored.medicationAdherence, original)
    }

    func testNewDailyMedicationIsNotWrittenOntoAPastDay() throws {
        let harness = try makeHarness()
        let past = Calendar.current.date(byAdding: .day, value: -9, to: Date())!
        try harness.logs.persistLog(DailyLog(date: past, mood: 5, notes: "Quiet day"))
        harness.viewModel.settings.trackMeds = true
        harness.viewModel.loadLogData(for: past)
        let before = harness.viewModel.logData.medicationAdherence

        XCTAssertEqual(
            harness.viewModel.addMedication(
                name: "Vitamin D",
                dosage: "1000 IU",
                instructions: "With food",
                schedule: .everyDay
            ),
            .saved
        )
        XCTAssertEqual(
            harness.repo.getTrackedMedications().first { $0.name == "Vitamin D" }?.instructions,
            "With food"
        )
        XCTAssertEqual(harness.viewModel.logData.medicationAdherence, before)
        harness.viewModel.saveLog(showFeedback: false)
        let pastLog = try XCTUnwrap(try harness.logs.loadLog(for: past))
        XCTAssertTrue(pastLog.medicationAdherence.isEmpty)
        XCTAssertEqual(pastLog.notes, "Quiet day")

        harness.viewModel.loadLogData(for: Date())
        XCTAssertEqual(harness.viewModel.dailyMedicationEntries.map(\.medicationName), ["Vitamin D"])
        XCTAssertEqual(
            harness.viewModel.addMedication(name: "Rescue", dosage: "", schedule: .asNeeded),
            .saved
        )
        XCTAssertEqual(harness.viewModel.asNeededMedicationEntries.map(\.medicationName), ["Rescue"])
        XCTAssertFalse(harness.viewModel.dailyMedicationEntries.contains { $0.medicationName == "Rescue" })
    }

    func testPastDayListsScheduledMedicationsToCheckOff() throws {
        let harness = try makeHarness()
        let ids = try insertScheduledMedications(harness.repo)
        let past = Calendar.current.date(byAdding: .day, value: -1, to: Date())!

        harness.viewModel.load()
        harness.viewModel.loadLogData(for: past)

        XCTAssertFalse(harness.viewModel.isViewingToday)
        XCTAssertEqual(harness.viewModel.dailyMedicationEntries.map(\.medicationId), [ids.fiber, ids.famotidine])
        XCTAssertEqual(harness.viewModel.dailyMedicationEntries.map(\.wasTaken), [false, false])
        XCTAssertEqual(harness.viewModel.asNeededMedicationEntries.map(\.medicationId), [ids.rescue])
        XCTAssertEqual(harness.viewModel.totalDailyMedicationCount, 2)
        XCTAssertEqual(harness.viewModel.takenDailyMedicationCount, 0)
        XCTAssertTrue(harness.viewModel.canMarkAllDailyMedications)

        XCTAssertTrue(harness.viewModel.flushPendingChanges())
        XCTAssertNil(try harness.logs.loadLog(for: past), "Viewing a past day must not write a log")
    }

    func testPastDayKeepsStoredRowsAndAddsOnlyMissingScheduledMedications() throws {
        let harness = try makeHarness()
        let ids = try insertScheduledMedications(harness.repo)
        let past = Calendar.current.date(byAdding: .day, value: -6, to: Date())!
        let stored = [
            MedicationAdherence(medicationId: ids.famotidine, medicationName: "Pepcid", wasTaken: true, notes: "late"),
            MedicationAdherence(medicationId: -1, medicationName: "Fiber", wasTaken: true, isAsNeeded: true, dosage: "1 tsp")
        ]
        try harness.logs.persistLog(DailyLog(date: past, medicationAdherence: stored, notes: "Logged already"))
        let rawBefore: String? = try fetchOne(harness.database, sql: "SELECT medicationAdherenceJSON FROM dailyLog")

        harness.viewModel.loadLogData(for: past)

        XCTAssertEqual(Array(harness.viewModel.logData.medicationAdherence.prefix(2)), stored)
        XCTAssertEqual(
            harness.viewModel.logData.medicationAdherence.map(\.medicationId),
            [ids.famotidine, -1, ids.rescue],
            "A stored one-off with the same name is not listed twice"
        )
        XCTAssertEqual(harness.viewModel.takenDailyMedicationCount, 1)

        harness.viewModel.logData.notes = "Still here"
        harness.viewModel.scheduleAutoSave(for: .notes)
        XCTAssertTrue(harness.viewModel.flushPendingChanges())
        let rawAfter: String? = try fetchOne(harness.database, sql: "SELECT medicationAdherenceJSON FROM dailyLog")
        XCTAssertEqual(rawAfter, rawBefore)
    }

    func testCheckingAMedicationOnAPastDayWritesThatDayNotToday() throws {
        let harness = try makeHarness()
        let ids = try insertScheduledMedications(harness.repo)
        let past = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        harness.viewModel.load()
        harness.viewModel.loadLogData(for: past)

        let famotidine = try XCTUnwrap(harness.viewModel.dailyMedicationEntries.first { $0.medicationId == ids.famotidine })
        harness.viewModel.toggleMedicationTaken(famotidine)
        harness.viewModel.scheduleAutoSave(for: .medicationAdherence)
        XCTAssertTrue(harness.viewModel.flushPendingChanges())

        let pastLog = try XCTUnwrap(try harness.logs.loadLog(for: past))
        XCTAssertEqual(pastLog.medicationAdherence.first { $0.medicationId == ids.famotidine }?.wasTaken, true)
        XCTAssertEqual(pastLog.medicationsTaken, ["Famotidine"])
        XCTAssertNil(try harness.logs.loadLog(for: Date()), "Today must not receive the past dose")

        harness.viewModel.loadLogData(for: Date())
        XCTAssertEqual(harness.viewModel.takenDailyMedicationCount, 0)
        harness.viewModel.loadLogData(for: past)
        XCTAssertEqual(harness.viewModel.takenDailyMedicationCount, 1)
        XCTAssertEqual(harness.viewModel.totalDailyMedicationCount, 2)
    }

    func testMarkAllOnAPastDayWritesThatDayNotToday() throws {
        let harness = try makeHarness()
        _ = try insertScheduledMedications(harness.repo)
        let past = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        harness.viewModel.load()
        harness.viewModel.loadLogData(for: past)

        XCTAssertEqual(harness.viewModel.markAllDailyMedicationsTaken(keepsUndoUntilDismissed: true), 2)

        let pastLog = try XCTUnwrap(try harness.logs.loadLog(for: past))
        XCTAssertEqual(
            pastLog.medicationAdherence.filter { !$0.isAsNeeded }.map(\.wasTaken),
            [true, true]
        )
        XCTAssertEqual(pastLog.medicationsTaken, ["Fiber", "Famotidine"])
        XCTAssertNil(try harness.logs.loadLog(for: Date()))
        XCTAssertFalse(harness.viewModel.canMarkAllDailyMedications)
    }

    func testOneOffMedicationOnAPastDaySavesToThatDay() throws {
        let harness = try makeHarness()
        _ = try insertScheduledMedications(harness.repo)
        let past = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        harness.viewModel.load()
        harness.viewModel.loadLogData(for: past)

        XCTAssertEqual(
            harness.viewModel.addMedication(name: "Melatonin", dosage: "3 mg", schedule: .justToday),
            .loggedForThisDay
        )
        harness.viewModel.scheduleAutoSave(for: .medicationAdherence)
        XCTAssertTrue(harness.viewModel.flushPendingChanges())

        XCTAssertEqual(harness.viewModel.justTodayMedicationEntries.map(\.medicationName), ["Melatonin"])
        let pastLog = try XCTUnwrap(try harness.logs.loadLog(for: past))
        let entry = try XCTUnwrap(pastLog.medicationAdherence.first { $0.isJustToday })
        XCTAssertEqual(entry.medicationName, "Melatonin")
        XCTAssertEqual(entry.dosage, "3 mg")
        XCTAssertTrue(entry.wasTaken)
        XCTAssertEqual(pastLog.medicationsTaken, ["Melatonin"])
        XCTAssertNil(try harness.logs.loadLog(for: Date()))
        XCTAssertFalse(harness.repo.getTrackedMedications().contains { $0.name == "Melatonin" })
    }

    func testMedicationsCardStartsExpandedAndFoldsToItsHeaderOnAPastDay() throws {
        let harness = try makeHarness()
        _ = try insertScheduledMedications(harness.repo)
        harness.viewModel.load()
        harness.viewModel.loadLogData(for: Calendar.current.date(byAdding: .day, value: -1, to: Date())!)
        let suite = "MedicationsCardCollapse.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        func renderedHeight() -> CGFloat {
            let card = TodayMedicationsSection(viewModel: harness.viewModel)
                .frame(width: 390)
                .defaultAppStorage(defaults)
            return ImageRenderer(content: card).uiImage?.size.height ?? 0
        }

        let byDefault = renderedHeight()
        defaults.set(true, forKey: Constants.TODAY_MEDICATIONS_COLLAPSED)
        let collapsed = renderedHeight()
        defaults.set(false, forKey: Constants.TODAY_MEDICATIONS_COLLAPSED)
        let expanded = renderedHeight()

        XCTAssertGreaterThan(collapsed, 0, "The header stays visible when folded")
        XCTAssertEqual(byDefault, expanded, "The card starts expanded")
        XCTAssertGreaterThan(expanded, collapsed + 100, "Folding hides the medication rows")
    }

    private func insertScheduledMedications(
        _ repo: MedicationRepository
    ) throws -> (fiber: Int64, famotidine: Int64, rescue: Int64) {
        let fiber = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Fiber", dosage: "2 tsp"),
            changeType: "added",
            newValue: "Fiber"
        ))
        let famotidine = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Famotidine", dosage: "40 mg"),
            changeType: "added",
            newValue: "Famotidine"
        ))
        let rescue = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Rescue", isAsNeeded: true),
            changeType: "added",
            newValue: "Rescue"
        ))
        return (fiber, famotidine, rescue)
    }

    func testResumeFromTheEditSheetShowsTheMedicationOnToday() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        let id = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Lisinopril", dosage: "10 mg"),
            changeType: "added",
            newValue: "Lisinopril"
        ))
        XCTAssertTrue(harness.repo.stopTracking(id: id))
        harness.viewModel.load()
        XCTAssertTrue(harness.viewModel.dailyMedicationEntries.isEmpty)

        XCTAssertTrue(harness.viewModel.resumeTrackingMedication(id: id))

        XCTAssertEqual(harness.repo.getMedication(id: id)?.isActive, true)
        XCTAssertEqual(harness.viewModel.dailyMedicationEntries.map(\.medicationId), [id])
        XCTAssertTrue(harness.repo.getStoppedMedications().isEmpty)
    }

    func testUndoRestoresARemovedDoseExactlyAfterTheDayChanges() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        let entry = MedicationAdherence(
            medicationId: -1,
            medicationName: "Tylenol",
            wasTaken: true,
            isAsNeeded: true,
            notes: "at 8:00",
            dosage: "500 mg"
        )
        let originalTaken = ["Tylenol", "kept-name"]
        try harness.logs.persistLog(DailyLog(
            date: Date(),
            medicationsTaken: originalTaken,
            medicationAdherence: [entry]
        ))
        harness.viewModel.load()
        let rawBefore: String? = try fetchOne(harness.database, sql: "SELECT medicationAdherenceJSON FROM dailyLog")

        harness.viewModel.removeJustTodayMedication(name: "Tylenol", keepsUndoUntilDismissed: true)

        let removed = try XCTUnwrap(try harness.logs.loadLog(for: Date()))
        XCTAssertTrue(removed.medicationAdherence.isEmpty)
        XCTAssertEqual(removed.medicationsTaken, [])
        XCTAssertNotEqual(removed.medicationAdherenceJSON, rawBefore)
        XCTAssertNotNil(harness.viewModel.pendingJustTodayRemoval)
        XCTAssertTrue(harness.viewModel.justTodayMedicationEntries.isEmpty)

        let otherDay = Calendar.current.date(byAdding: .day, value: -3, to: Date())!
        harness.viewModel.loadLogData(for: otherDay)
        XCTAssertNotNil(harness.viewModel.pendingJustTodayRemoval, "Changing the day keeps the undo")

        harness.viewModel.undoJustTodayRemoval()
        XCTAssertNil(harness.viewModel.pendingJustTodayRemoval)

        let restored = try XCTUnwrap(try harness.logs.loadLog(for: Date()))
        XCTAssertEqual(restored.medicationAdherence, [entry])
        XCTAssertEqual(restored.medicationAdherence.first?.wasTaken, true)
        XCTAssertEqual(restored.medicationAdherence.first?.notes, "at 8:00")
        XCTAssertEqual(restored.medicationAdherence.first?.dosage, "500 mg")
        XCTAssertEqual(restored.medicationsTaken, originalTaken)
        XCTAssertEqual(restored.medicationAdherenceJSON, rawBefore)
        let other = try harness.logs.loadLog(for: otherDay)
        XCTAssertNil(other)
    }

    func testMarkAllTakesOnlyUntakenDailyMedicationsAndUndoRestoresThePriorState() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        let morning = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Morning"),
            changeType: "added",
            newValue: "Morning"
        ))
        let evening = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Evening"),
            changeType: "added",
            newValue: "Evening"
        ))
        let rescue = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Rescue", isAsNeeded: true),
            changeType: "added",
            newValue: "Rescue"
        ))
        let original = [
            MedicationAdherence(medicationId: morning, medicationName: "Morning", wasTaken: true),
            MedicationAdherence(medicationId: evening, medicationName: "Evening", wasTaken: false),
            MedicationAdherence(medicationId: rescue, medicationName: "Rescue", wasTaken: false, isAsNeeded: true),
            MedicationAdherence(
                medicationId: -1,
                medicationName: "Tylenol",
                wasTaken: true,
                isAsNeeded: true,
                notes: "at 8:00",
                dosage: "500 mg"
            )
        ]
        let originalTaken = ["Morning", "kept-name"]
        try harness.logs.persistLog(DailyLog(
            date: Date(),
            medicationsTaken: originalTaken,
            medicationAdherence: original
        ))
        harness.viewModel.load()

        XCTAssertTrue(harness.viewModel.canMarkAllDailyMedications)
        XCTAssertEqual(
            harness.viewModel.markAllDailyMedicationsTaken(keepsUndoUntilDismissed: true),
            1
        )
        XCTAssertEqual(
            harness.viewModel.dailyMedicationEntries.map(\.medicationName),
            ["Morning", "Evening"]
        )
        XCTAssertEqual(harness.viewModel.dailyMedicationEntries.map(\.wasTaken), [true, true])
        XCTAssertEqual(harness.viewModel.asNeededMedicationEntries.map(\.wasTaken), [false])
        XCTAssertEqual(harness.viewModel.justTodayMedicationEntries.map(\.wasTaken), [true])
        XCTAssertEqual(harness.viewModel.medicationUndoMessage, "Marked 1 as taken.")
        XCTAssertFalse(harness.viewModel.canMarkAllDailyMedications)

        let otherDay = Calendar.current.date(byAdding: .day, value: -4, to: Date())!
        harness.viewModel.loadLogData(for: otherDay)
        XCTAssertNotNil(harness.viewModel.pendingDailyMark)
        harness.viewModel.undoMarkAllDailyMedications()

        let restored = try XCTUnwrap(try harness.logs.loadLog(for: Date()))
        XCTAssertEqual(restored.medicationAdherence, original)
        XCTAssertEqual(restored.medicationAdherence.map(\.wasTaken), [true, false, false, true])
        XCTAssertEqual(restored.medicationsTaken, originalTaken)
        XCTAssertNil(harness.viewModel.pendingDailyMark)
    }

    func testMarkAllLeavesAsNeededDosesAloneWhenEveryDailyMedicationIsTaken() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        let morning = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Morning"),
            changeType: "added",
            newValue: "Morning"
        ))
        let rescue = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Rescue", isAsNeeded: true),
            changeType: "added",
            newValue: "Rescue"
        ))
        let original = [
            MedicationAdherence(medicationId: morning, medicationName: "Morning", wasTaken: true),
            MedicationAdherence(medicationId: rescue, medicationName: "Rescue", wasTaken: false, isAsNeeded: true)
        ]
        try harness.logs.persistLog(DailyLog(date: Date(), medicationAdherence: original))
        harness.viewModel.load()

        XCTAssertFalse(harness.viewModel.canMarkAllDailyMedications)
        XCTAssertEqual(harness.viewModel.markAllDailyMedicationsTaken(keepsUndoUntilDismissed: true), 0)
        XCTAssertEqual(harness.viewModel.logData.medicationAdherence, original)
        XCTAssertNil(harness.viewModel.pendingDailyMark)
        XCTAssertNil(harness.viewModel.medicationUndoMessage)
    }

    func testDetailSummaryCombinesDosageAndInstructionsAndCountsDailyProgress() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        let dailyBoth = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Lisinopril", dosage: "10 mg", instructions: "With breakfast"),
            changeType: "added",
            newValue: "Lisinopril"
        ))
        let dailyInstructionsOnly = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Magnesium", dosage: "", instructions: "Before bed"),
            changeType: "added",
            newValue: "Magnesium"
        ))
        let prn = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Ibuprofen", dosage: "200 mg", instructions: "With food", isAsNeeded: true),
            changeType: "added",
            newValue: "Ibuprofen"
        ))
        harness.viewModel.load()
        _ = harness.viewModel.addMedication(name: "Tylenol", dosage: "500 mg", schedule: .justToday)

        let lisinoprilEntry = try XCTUnwrap(harness.viewModel.dailyMedicationEntries.first { $0.medicationId == dailyBoth })
        let magnesiumEntry = try XCTUnwrap(harness.viewModel.dailyMedicationEntries.first { $0.medicationId == dailyInstructionsOnly })
        let ibuprofenEntry = try XCTUnwrap(harness.viewModel.asNeededMedicationEntries.first { $0.medicationId == prn })
        let tylenolEntry = try XCTUnwrap(harness.viewModel.justTodayMedicationEntries.first)

        XCTAssertEqual(harness.viewModel.instructionsLabel(for: lisinoprilEntry), "With breakfast")
        XCTAssertEqual(harness.viewModel.detailSummary(for: lisinoprilEntry), "10 mg · With breakfast")
        XCTAssertEqual(harness.viewModel.detailSummary(for: magnesiumEntry), "Before bed")
        XCTAssertEqual(harness.viewModel.detailSummary(for: ibuprofenEntry), "200 mg · With food")
        XCTAssertEqual(harness.viewModel.instructionsLabel(for: tylenolEntry), "")
        XCTAssertEqual(harness.viewModel.detailSummary(for: tylenolEntry), "500 mg")

        XCTAssertEqual(harness.viewModel.totalDailyMedicationCount, 2)
        XCTAssertEqual(harness.viewModel.takenDailyMedicationCount, 0)

        harness.viewModel.toggleMedicationTaken(lisinoprilEntry)
        harness.viewModel.toggleMedicationTaken(ibuprofenEntry)
        XCTAssertEqual(harness.viewModel.takenDailyMedicationCount, 1)

        harness.viewModel.toggleMedicationTaken(magnesiumEntry)
        XCTAssertEqual(harness.viewModel.takenDailyMedicationCount, 2)
    }

    func testConfirmResumeUpdatesInstructionsWhenProvided() throws {
        let harness = try makeHarness()
        harness.viewModel.settings.trackMeds = true
        let id = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Vitamin D", dosage: "1000 IU", instructions: "Morning"),
            changeType: "added",
            newValue: "Vitamin D"
        ))
        XCTAssertTrue(harness.repo.stopTracking(id: id))
        harness.viewModel.load()

        XCTAssertTrue(harness.viewModel.confirmResume(
            id: id,
            dosage: "2000 IU",
            instructions: "With lunch",
            asNeeded: false
        ))

        let resumed = try XCTUnwrap(harness.repo.getMedication(id: id))
        XCTAssertTrue(resumed.isActive)
        XCTAssertEqual(resumed.dosage, "2000 IU")
        XCTAssertEqual(resumed.instructions, "With lunch")
    }

    private func assertPastDaySurvives(_ change: (MedicationRepository, Int64) -> Void) throws {
        let harness = try makeHarness()
        let id = try XCTUnwrap(harness.repo.insertMedicationWithHistory(
            TrackedMedication(name: "Lisinopril", dosage: "10 mg", instructions: "Morning"),
            changeType: "added",
            newValue: "Lisinopril"
        ))
        let past = Calendar.current.date(byAdding: .day, value: -18, to: Date())!
        let original = [
            MedicationAdherence(medicationId: id, medicationName: "Lisinopril", wasTaken: false, notes: "with breakfast"),
            MedicationAdherence(medicationId: -1, medicationName: "Tylenol", wasTaken: true, isAsNeeded: true, notes: "headache")
        ]
        try harness.logs.persistLog(DailyLog(date: past, mood: 4, medicationAdherence: original, notes: "Logged already"))
        change(harness.repo, id)
        let rawBefore: String? = try fetchOne(harness.database, sql: "SELECT medicationAdherenceJSON FROM dailyLog")

        harness.viewModel.settings.trackMeds = true
        harness.viewModel.loadLogData(for: past)
        XCTAssertEqual(harness.viewModel.logData.medicationAdherence, original)
        XCTAssertFalse(harness.viewModel.isViewingToday)

        harness.viewModel.logData.notes = "Still here"
        harness.viewModel.scheduleAutoSave(for: .notes)
        XCTAssertTrue(harness.viewModel.flushPendingChanges())
        let rawAfter: String? = try fetchOne(harness.database, sql: "SELECT medicationAdherenceJSON FROM dailyLog")
        XCTAssertEqual(rawAfter, rawBefore)

        harness.viewModel.saveLog(showFeedback: false)
        let stored = try XCTUnwrap(try harness.logs.loadLog(for: past))
        XCTAssertEqual(stored.medicationAdherence, original)
        XCTAssertEqual(stored.notes, "Still here")
        XCTAssertEqual(stored.mood, 4)
    }

    private struct Harness {
        var database: TestDatabaseManager
        var repo: MedicationRepository
        var logs: LogsRepo
        var viewModel: TodayViewModel
    }

    private func makeHarness() throws -> Harness {
        let database = try TestDatabaseManager()
        let revisions = TestRevisionSource()
        let repo = MedicationRepository(databaseManager: database, analyticsRevisionSource: revisions)
        let logs = LogsRepo(databaseManager: database, analyticsRevisionSource: revisions)
        var settings = UserSettings.default
        settings.trackMeds = true
        let viewModel = TodayViewModel(
            logsRepository: logs,
            symptomsRepository: MockSymptomsRepository(),
            settingsRepository: MockUserSettingsRepository(settings: settings),
            medicationRepository: repo,
            bowelMovementRepository: MockBowelMovementRepository(),
            cycleRepository: MockCycleRepository(),
            toastManager: MockToastManager()
        )
        return Harness(database: database, repo: repo, logs: logs, viewModel: viewModel)
    }
}

private func fetchOne<T: DatabaseValueConvertible>(_ database: TestDatabaseManager, sql: String) throws -> T? {
    try database.read { try T.fetchOne($0, sql: sql) }
}

final class MedicationSettingsPresentationTests: XCTestCase {
    func testReorderHelperMovesWithinSectionAndPersistsCombinedOrder() throws {
        let database = try TestDatabaseManager()
        let repo = MedicationRepository(databaseManager: database, analyticsRevisionSource: TestRevisionSource())

        let firstDaily = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Morning A"),
            changeType: "added",
            newValue: "Morning A"
        ))
        let secondDaily = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Morning B"),
            changeType: "added",
            newValue: "Morning B"
        ))
        let firstPRN = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Rescue A", isAsNeeded: true),
            changeType: "added",
            newValue: "Rescue A"
        ))
        let secondPRN = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Rescue B", isAsNeeded: true),
            changeType: "added",
            newValue: "Rescue B"
        ))

        let loaded = try repo.loadTrackedMedications()
        let daily = loaded.filter { !$0.isAsNeeded }
        let prn = loaded.filter(\.isAsNeeded)

        XCTAssertNil(MedicationReorderHelper.move(daily, at: 0, by: -1))
        XCTAssertNil(MedicationReorderHelper.move(daily, at: 1, by: 1))

        let movedDaily = try XCTUnwrap(MedicationReorderHelper.move(daily, at: 1, by: -1))
        let movedPRN = MedicationReorderHelper.move(prn, from: IndexSet(integer: 0), to: 2)
        let combined = MedicationReorderHelper.combinedOrderIDs(daily: movedDaily, asNeeded: movedPRN)
        XCTAssertEqual(combined, [secondDaily, firstDaily, secondPRN, firstPRN])

        try repo.reorderMedications(combined)
        XCTAssertEqual(try repo.loadTrackedMedications().compactMap(\.id), [secondDaily, firstDaily, secondPRN, firstPRN])
    }

    func testActiveMedicationsStatusReturnsOnlyActiveMedications() throws {
        let database = try TestDatabaseManager()
        let repo = MedicationRepository(databaseManager: database, analyticsRevisionSource: TestRevisionSource())
        let activeID = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Lisinopril"),
            changeType: "added",
            newValue: "Lisinopril"
        ))
        let stoppedID = try XCTUnwrap(repo.insertMedicationWithHistory(
            TrackedMedication(name: "Ibuprofen", isAsNeeded: true),
            changeType: "added",
            newValue: "Ibuprofen"
        ))
        XCTAssertTrue(repo.stopTracking(id: stoppedID))

        let status = CurrentMedicationActivityStatus(repository: repo)
        XCTAssertEqual(status.activeMedications().map(\.id), [activeID])
        XCTAssertEqual(status.stoppedMedications().map(\.id), [stoppedID])
    }

    func testTimelinePresentationGroupsFiltersAndFormatsStoppedAndResumed() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day1Early = calendar.date(from: DateComponents(year: 2026, month: 4, day: 10, hour: 8, minute: 0))!
        let day1Late = calendar.date(from: DateComponents(year: 2026, month: 4, day: 10, hour: 19, minute: 30))!
        let day2 = calendar.date(from: DateComponents(year: 2026, month: 4, day: 12, hour: 9, minute: 15))!

        let added = MedicationHistoryEntry(
            medicationId: 1,
            medicationName: "Lisinopril",
            changeType: "added",
            changeDate: day1Early,
            newValue: "Lisinopril"
        )
        let dosage = MedicationHistoryEntry(
            medicationId: 1,
            medicationName: "Lisinopril",
            changeType: "dosage_changed",
            changeDate: day1Late,
            oldValue: "10 mg",
            newValue: "20 mg"
        )
        let stopped = MedicationHistoryEntry(
            medicationId: 2,
            medicationName: "Ibuprofen",
            changeType: "stopped",
            changeDate: day2,
            oldValue: "active",
            newValue: "stopped"
        )
        let resumed = MedicationHistoryEntry(
            medicationId: 2,
            medicationName: "Ibuprofen",
            changeType: "resumed",
            changeDate: day2.addingTimeInterval(3600),
            oldValue: "stopped",
            newValue: "active"
        )

        let groups = MedicationTimelinePresentation.groupByDay([added, stopped, dosage, resumed], calendar: calendar)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].dayStart, calendar.startOfDay(for: day2))
        XCTAssertEqual(groups[0].entries.map(\.changeType), ["resumed", "stopped"])
        XCTAssertEqual(groups[1].dayStart, calendar.startOfDay(for: day1Early))
        XCTAssertEqual(groups[1].entries.map(\.changeType), ["dosage_changed", "added"])

        let filtered = MedicationTimelinePresentation.filter([added, dosage, stopped, resumed], query: "ibu")
        XCTAssertEqual(filtered.map(\.medicationName), ["Ibuprofen", "Ibuprofen"])

        let stoppedDisplay = MedicationTimelinePresentation.display(for: stopped)
        XCTAssertEqual(stoppedDisplay.title, "Stopped tracking Ibuprofen")
        XCTAssertEqual(stoppedDisplay.badge, "Stopped")
        XCTAssertNil(stoppedDisplay.detail)

        let resumedDisplay = MedicationTimelinePresentation.display(for: resumed)
        XCTAssertEqual(resumedDisplay.title, "Resumed Ibuprofen")
        XCTAssertEqual(resumedDisplay.badge, "Resumed")
        XCTAssertNil(resumedDisplay.detail)

        let dosageDisplay = MedicationTimelinePresentation.display(for: dosage)
        XCTAssertEqual(dosageDisplay.badge, "Dosage")
        XCTAssertEqual(dosageDisplay.detail, "10 mg → 20 mg")
    }

    func testMedicationRowIDsAreUniqueForDuplicateStoredEntries() {
        // 1.7 let the same one-time medication be added twice on a day; logs can also
        // repeat a tracked id. The card's ForEach needs one distinct id per row.
        let entries = [
            MedicationAdherence(medicationId: 4, medicationName: "Lisinopril", wasTaken: true),
            MedicationAdherence(medicationId: 4, medicationName: "Lisinopril"),
            MedicationAdherence(medicationId: MedicationAdherence.oneTimeMedicationID, medicationName: "Advil", wasTaken: true),
            MedicationAdherence(medicationId: MedicationAdherence.oneTimeMedicationID, medicationName: "Advil", wasTaken: true),
            MedicationAdherence(medicationId: MedicationAdherence.oneTimeMedicationID, medicationName: "Advil#1", wasTaken: true)
        ]

        let rows = MedicationRow.rows(for: entries)

        XCTAssertEqual(rows.map(\.id), ["tracked:4", "tracked:4#1", "once:Advil", "once:Advil#1", "once:Advil#1#1"])
        XCTAssertEqual(Set(rows.map(\.id)).count, entries.count)
        XCTAssertEqual(rows.map(\.index), Array(entries.indices))
        XCTAssertEqual(rows.map(\.entry), entries)
    }

    func testMedicationRowIDsStayStableWithoutDuplicates() {
        let entries = [
            MedicationAdherence(medicationId: 7, medicationName: "Metformin"),
            MedicationAdherence(medicationId: MedicationAdherence.oneTimeMedicationID, medicationName: "Zyrtec", wasTaken: true)
        ]

        XCTAssertEqual(MedicationRow.rows(for: entries).map(\.id), ["tracked:7", "once:Zyrtec"])
        XCTAssertTrue(MedicationRow.rows(for: []).isEmpty)
    }
}
