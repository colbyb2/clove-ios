import Foundation
import GRDB

@Observable
final class MedicationRepository {
    static let shared = MedicationRepository(databaseManager: DatabaseManager.shared)

    private let databaseManager: DatabaseManaging
    private let analyticsRevisionSource: any AnalyticsRevisionProviding

    init(
        databaseManager: DatabaseManaging,
        analyticsRevisionSource: any AnalyticsRevisionProviding = AnalyticsRevisionSource.shared
    ) {
        self.databaseManager = databaseManager
        self.analyticsRevisionSource = analyticsRevisionSource
    }
    
    // MARK: - TrackedMedication Methods
    
    func getTrackedMedications() -> [TrackedMedication] {
        (try? loadTrackedMedications()) ?? []
    }

    func loadTrackedMedications() throws -> [TrackedMedication] {
        try databaseManager.read { db in
            try TrackedMedication
                .filter(Column("isActive") == true)
                .order(Column("sortOrder").asc, Column("id").asc)
                .fetchAll(db)
        }
    }

    func reorderMedications(_ ids: [Int64]) throws {
        try databaseManager.write { db in
            for (index, id) in ids.enumerated() {
                try db.execute(
                    sql: "UPDATE trackedMedication SET sortOrder = ? WHERE id = ?",
                    arguments: [index, id]
                )
            }
        }
        analyticsRevisionSource.bump(reason: .medication)
    }

    func getStoppedMedications() -> [TrackedMedication] {
        medications(active: false)
    }

    func getMedication(id: Int64) -> TrackedMedication? {
        do {
            return try databaseManager.read { db in
                try TrackedMedication.fetchOne(db, key: id)
            }
        } catch {
            print("Error loading medication \(id): \(error)")
            return nil
        }
    }

    func stopTracking(id: Int64) -> Bool {
        setTracking(id: id, active: false, changeType: "stopped", note: "Stopped tracking")
    }

    func resumeTracking(id: Int64) -> Bool {
        setTracking(id: id, active: true, changeType: "resumed", note: "Resumed tracking")
    }

    private func medications(active: Bool) -> [TrackedMedication] {
        do {
            return try databaseManager.read { db in
                try TrackedMedication
                    .filter(Column("isActive") == active)
                    .order(Column("sortOrder").asc, Column("id").asc)
                    .fetchAll(db)
            }
        } catch {
            print("Error loading tracked medications: \(error)")
            return []
        }
    }

    /// Flips `isActive` with SQL. Model encoding omits `isActive` when it is true,
    /// so a Codable update cannot turn a stopped row back on.
    private func setTracking(id: Int64, active: Bool, changeType: String, note: String) -> Bool {
        do {
            guard let current = getMedication(id: id) else { return false }
            if current.isActive == active { return true }
            try databaseManager.write { db in
                try db.execute(
                    sql: "UPDATE trackedMedication SET isActive = ? WHERE id = ?",
                    arguments: [active, id]
                )
                var historyEntry = MedicationHistoryEntry(
                    medicationId: id,
                    medicationName: current.name,
                    changeType: changeType,
                    oldValue: current.isActive ? "active" : "stopped",
                    newValue: active ? "active" : "stopped",
                    notes: note
                )
                try historyEntry.insert(db)
            }
            analyticsRevisionSource.bump(reason: .medication)
            return true
        } catch {
            print("Error updating medication tracking state: \(error)")
            return false
        }
    }
    
    func saveMedication(_ medication: TrackedMedication) -> Bool {
        do {
            try databaseManager.write { db in
                let saved = medication
                try saved.save(db)
                let id = saved.id ?? db.lastInsertedRowID
                try DynamicMetricIdentityStore.registerAlias(
                    family: .medication,
                    sourceID: id,
                    name: saved.name,
                    in: db
                )
            }
            analyticsRevisionSource.bump(reason: .medication)
            return true
        } catch {
            print("Error saving medication: \(error)")
            return false
        }
    }
    
    func updateMedication(id: Int64, name: String, dosage: String, instructions: String, isAsNeeded: Bool) -> Bool {
        do {
            // Get the current medication to compare changes
            let currentMedication = try databaseManager.read { db in
                try TrackedMedication.fetchOne(db, key: id)
            }
            
            guard let current = currentMedication else {
                print("Error: Medication with ID \(id) not found")
                return false
            }
            
            try databaseManager.write { db in
                let medication = TrackedMedication(name: name, dosage: dosage, instructions: instructions, isAsNeeded: isAsNeeded)
                var updatedMedication = medication
                updatedMedication.id = id
                updatedMedication.isActive = current.isActive
                updatedMedication.sortOrder = current.sortOrder
                try updatedMedication.update(db)
                try DynamicMetricIdentityStore.registerAlias(
                    family: .medication,
                    sourceID: id,
                    name: name,
                    in: db
                )
                
                // Create history entries for changes
                try createUpdateHistoryEntries(
                    db: db,
                    medicationId: id,
                    medicationName: name,
                    current: current,
                    updated: updatedMedication
                )
            }
            analyticsRevisionSource.bump(reason: .medication)
            return true
        } catch {
            print("Error updating medication: \(error)")
            return false
        }
    }
    
    func deleteMedication(id: Int64) -> Bool {
        do {
            // Get the medication before deleting it for history
            let medicationToDelete = try databaseManager.read { db in
                try TrackedMedication.fetchOne(db, key: id)
            }
            
            guard let medication = medicationToDelete else {
                print("Error: Medication with ID \(id) not found")
                return false
            }
            
            try databaseManager.write { db in
                // Create history entry for deletion
                let historyEntry = MedicationHistoryEntry(
                    medicationId: id,
                    medicationName: medication.name,
                    changeType: "removed",
                    oldValue: medication.name,
                    notes: "Medication removed from tracking"
                )
                try historyEntry.save(db)
                
                // Delete the medication
                try db.execute(sql: "DELETE FROM trackedMedication WHERE id = ?", arguments: [id])
            }
            analyticsRevisionSource.bump(reason: .medication)
            return true
        } catch {
            print("Error deleting medication: \(error)")
            return false
        }
    }
    
    // MARK: - MedicationHistoryEntry Methods
    
    func getMedicationHistory(for medicationId: Int64? = nil) -> [MedicationHistoryEntry] {
        do {
            return try databaseManager.read { db in
                if let medicationId = medicationId {
                    return try MedicationHistoryEntry.fetchAll(db, sql: "SELECT * FROM medicationHistoryEntry WHERE medicationId = ? ORDER BY changeDate DESC", arguments: [medicationId])
                } else {
                    return try MedicationHistoryEntry.fetchAll(db, sql: "SELECT * FROM medicationHistoryEntry ORDER BY changeDate DESC")
                }
            }
        } catch {
            print("Error loading medication history: \(error)")
            return []
        }
    }
    
    func addHistoryEntry(_ entry: MedicationHistoryEntry) -> Bool {
        do {
            try databaseManager.write { db in
                try entry.save(db)
            }
            analyticsRevisionSource.bump(reason: .medication)
            return true
        } catch {
            print("Error saving medication history entry: \(error)")
            return false
        }
    }
    
    // MARK: - Helper Methods for Automatic History Tracking
    
    func saveMedicationWithHistory(_ medication: TrackedMedication, changeType: String, oldValue: String? = nil, newValue: String? = nil) -> Bool {
        insertMedicationWithHistory(medication, changeType: changeType, oldValue: oldValue, newValue: newValue) != nil
    }

    func insertMedicationWithHistory(_ medication: TrackedMedication, changeType: String, oldValue: String? = nil, newValue: String? = nil) -> Int64? {
        do {
            let newID = try databaseManager.writeReturning { db -> Int64 in
                var saved = medication
                saved.isActive = true
                let nextOrder = try Int.fetchOne(
                    db,
                    sql: "SELECT COALESCE(MAX(sortOrder), -1) + 1 FROM trackedMedication"
                ) ?? 0
                saved.sortOrder = nextOrder
                try saved.insert(db)
                let id = saved.id ?? db.lastInsertedRowID
                try DynamicMetricIdentityStore.registerAlias(
                    family: .medication,
                    sourceID: id,
                    name: saved.name,
                    in: db
                )

                var historyEntry = MedicationHistoryEntry(
                    medicationId: id,
                    medicationName: saved.name,
                    changeType: changeType,
                    oldValue: oldValue,
                    newValue: newValue
                )
                try historyEntry.insert(db)
                return id
            }
            analyticsRevisionSource.bump(reason: .medication)
            return newID
        } catch {
            print("Error saving medication with history: \(error)")
            return nil
        }
    }
    
    // MARK: - Private Helper Methods
    
    private func createUpdateHistoryEntries(db: Database, medicationId: Int64, medicationName: String, current: TrackedMedication, updated: TrackedMedication) throws {
        // Check for name changes
        if current.name != updated.name {
            let historyEntry = MedicationHistoryEntry(
                medicationId: medicationId,
                medicationName: medicationName,
                changeType: "name_changed",
                oldValue: current.name,
                newValue: updated.name
            )
            try historyEntry.save(db)
        }
        
        // Check for dosage changes
        if current.dosage != updated.dosage {
            let historyEntry = MedicationHistoryEntry(
                medicationId: medicationId,
                medicationName: medicationName,
                changeType: "dosage_changed",
                oldValue: current.dosage.isEmpty ? "No dosage" : current.dosage,
                newValue: updated.dosage.isEmpty ? "No dosage" : updated.dosage
            )
            try historyEntry.save(db)
        }
        
        // Check for instructions changes
        if current.instructions != updated.instructions {
            let historyEntry = MedicationHistoryEntry(
                medicationId: medicationId,
                medicationName: medicationName,
                changeType: "instructions_changed",
                oldValue: current.instructions.isEmpty ? "No instructions" : current.instructions,
                newValue: updated.instructions.isEmpty ? "No instructions" : updated.instructions
            )
            try historyEntry.save(db)
        }
        
        // Check for as-needed changes
        if current.isAsNeeded != updated.isAsNeeded {
            let historyEntry = MedicationHistoryEntry(
                medicationId: medicationId,
                medicationName: medicationName,
                changeType: "schedule_changed",
                oldValue: current.isAsNeeded ? "As needed" : "Regular schedule",
                newValue: updated.isAsNeeded ? "As needed" : "Regular schedule"
            )
            try historyEntry.save(db)
        }
    }
    
    // MARK: - Adherence Calculation Methods
    
    func calculateAdherencePercentage(for medicationId: Int64, days: Int = 30) -> Double {
        let startDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let endDate = Date()
        
        do {
            let logs = try databaseManager.read { db in
                try DailyLog.fetchAll(db, sql: "SELECT * FROM dailyLog WHERE date >= ? AND date <= ?", arguments: [startDate, endDate])
            }
            
            var totalDays = 0
            var takenDays = 0
            
            for log in logs {
                let adherence = log.medicationAdherence
                if let medicationAdherence = adherence.first(where: { $0.medicationId == medicationId }) {
                    totalDays += 1
                    if medicationAdherence.wasTaken {
                        takenDays += 1
                    }
                }
            }
            
            guard totalDays > 0 else { return 0.0 }
            return Double(takenDays) / Double(totalDays) * 100.0
            
        } catch {
            print("Error calculating adherence percentage: \(error)")
            return 0.0
        }
    }
    
    func calculateOverallAdherencePercentage(days: Int = 30) -> Double {
        let trackedMedications = getTrackedMedications()
        // Filter out as-needed medications from adherence calculation
        let regularMedications = trackedMedications.filter { !$0.isAsNeeded }
        guard !regularMedications.isEmpty else { return 0.0 }
        
        let adherencePercentages = regularMedications.compactMap { medication -> Double? in
            guard let id = medication.id else { return nil }
            return calculateAdherencePercentage(for: id, days: days)
        }
        
        guard !adherencePercentages.isEmpty else { return 0.0 }
        return adherencePercentages.reduce(0, +) / Double(adherencePercentages.count)
    }
    
    func getAdherenceInsights(days: Int = 30) -> [String: Any] {
        let trackedMedications = getTrackedMedications()
        // Filter out as-needed medications from adherence insights
        let regularMedications = trackedMedications.filter { !$0.isAsNeeded }
        var insights: [String: Any] = [:]
        
        let overallPercentage = calculateOverallAdherencePercentage(days: days)
        insights["overallPercentage"] = overallPercentage
        
        var medicationBreakdown: [[String: Any]] = []
        for medication in regularMedications {
            guard let id = medication.id else { continue }
            let percentage = calculateAdherencePercentage(for: id, days: days)
            medicationBreakdown.append([
                "name": medication.name,
                "percentage": percentage,
                "id": id,
                "isAsNeeded": medication.isAsNeeded
            ])
        }
        
        insights["medicationBreakdown"] = medicationBreakdown
        insights["totalMedications"] = regularMedications.count
        insights["totalMedicationsIncludingAsNeeded"] = trackedMedications.count
        
        return insights
    }
}

// MARK: - Protocol Conformance
extension MedicationRepository: MedicationRepositoryProtocol {}
