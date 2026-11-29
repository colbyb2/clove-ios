import Foundation
import GRDB

/// Collection of database migrations for the app
enum Migrations {
    /// All migrations in order they should be applied
    static let all: [Migration] = [
        InitialMigration(),
        UserSettingsMigration(),
        SymptomIdMigration(),
        WeatherFieldMigration(),
        WeatherSettingMigration(),
        MedicationTrackingMigration(),
        NotesTrackingMigration(),
        BowelMovementSettingMigration(),
        BowelMovementTableMigration(),
        BinarySymptomMigration(),
        FoodActivityTablesMigration(),
        FoodActivityDataMigration(),
        CycleTableMigration(),
        CycleSettingMigration(),
        HydrationMigration(),
        AutoSaveSettingMigration(),
        StableDynamicMetricIdentityMigration(),
        SavedAnalysisMigration(),
        AdvancedInsightsPersistenceMigration(),
        DailyLogDayKeyMigration(),
        CycleEndMarkerMigration(),
        SymptomActiveStateMigration(),
        SymptomDisplayOrderMigration(),
        ActivityCategoryTaxonomyMigration(),
        PacingPlanMigration(),
        CycleObservationsMigration(),
        CustomMetricsMigration(),
        CustomMetricMeasurementLockMigration(),
        SleepTrackingMigration(),
        MedicationActiveStateMigration(),
        MedicationSortOrderMigration()
    ]
}

struct PacingPlanMigration: Migration {
    var identifier: String { "pacingPlans_092226" }

    func migrate(_ db: Database) throws {
        try db.create(table: "pacingPlanItem") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("title", .text).notNull()
            table.column("date", .datetime).notNull()
            table.column("state", .text).notNull().defaults(to: PacingPlanState.planned.rawValue)
            table.column("sortOrder", .integer).notNull().defaults(to: 0)
            table.column("createdAt", .datetime).notNull()
            table.column("updatedAt", .datetime).notNull()
        }
        try db.create(
            index: "pacingPlanItem_date_order",
            on: "pacingPlanItem",
            columns: ["date", "sortOrder", "createdAt"]
        )
    }
}

struct ActivityCategoryTaxonomyMigration: Migration {
    var identifier: String { "activityCategoryTaxonomy_092226" }

    func migrate(_ db: Database) throws {
        try db.create(table: "activityCategory") { table in
            table.primaryKey("id", .text)
            table.column("name", .text).notNull()
            table.column("symbol", .text).notNull()
            table.column("colorHex", .text).notNull()
            table.column("isPreset", .boolean).notNull().defaults(to: false)
            table.column("sortOrder", .integer).notNull()
        }

        for preset in ActivityCategoryDefinition.presets {
            try preset.insert(db)
        }

        try db.alter(table: "activityEntry") { table in
            table.add(column: "categoryID", .text)
                .references("activityCategory", onDelete: .setDefault)
        }
        try db.execute(sql: "UPDATE activityEntry SET categoryID = category")
        try db.create(index: "activityEntry_categoryID", on: "activityEntry", columns: ["categoryID"])
    }
}

struct SymptomActiveStateMigration: Migration {
    var identifier: String { "symptomActiveState_091826" }

    func migrate(_ db: Database) throws {
        try db.alter(table: "trackedSymptom") { table in
            table.add(column: "isActive", .boolean).notNull().defaults(to: true)
        }
    }
}

struct CycleEndMarkerMigration: Migration {
    var identifier: String { "cycleEndMarker_091826" }

    func migrate(_ db: Database) throws {
        try db.alter(table: "cycle") { table in
            table.add(column: "isEndOfCycle", .boolean).notNull().defaults(to: false)
        }
    }
}

struct DailyLogDayKeyMigration: Migration {
    var identifier: String { "dailyLogDayKey_091826" }
    let calendar: Calendar

    init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    func migrate(_ db: Database) throws {
        try db.alter(table: "dailyLog") { table in
            table.add(column: "dayKey", .text).notNull().defaults(to: "")
        }

        let datedRows = try Row.fetchAll(db, sql: "SELECT id, date FROM dailyLog ORDER BY id ASC")
        for row in datedRows {
            let id: Int64 = row["id"]
            let date: Date = row["date"]
            try db.execute(
                sql: "UPDATE dailyLog SET dayKey = ? WHERE id = ?",
                arguments: [LocalDayKey.make(for: date, calendar: calendar), id]
            )
        }

        let logsByDay = Dictionary(grouping: try DailyLog.order(Column("id").asc).fetchAll(db), by: \.dayKey)
        var duplicateCount = 0
        for (dayKey, logs) in logsByDay where logs.count > 1 {
            duplicateCount += logs.count - 1
            let merged = merge(logs, dayKey: dayKey)
            let duplicateIDs = logs.dropFirst().compactMap(\.id)
            if !duplicateIDs.isEmpty {
                try DailyLog.filter(duplicateIDs.contains(Column("id"))).deleteAll(db)
            }
            try merged.update(db)
        }

        try db.create(
            index: "dailyLog_dayKey_unique",
            on: "dailyLog",
            columns: ["dayKey"],
            unique: true
        )

        if duplicateCount > 0 {
            print("DailyLog day-key migration merged \(duplicateCount) duplicate record(s)")
        }
    }

    private func merge(_ logs: [DailyLog], dayKey: String) -> DailyLog {
        let first = logs[0]
        var mood = first.mood
        var painLevel = first.painLevel
        var energyLevel = first.energyLevel
        var waterIntake = first.waterIntake
        var weather = first.weather
        var meals = first.meals
        var activities = first.activities
        var medications = first.medicationsTaken
        var notes = first.notes.map { [$0] } ?? []
        var flare = first.isFlareDay
        var ratings = first.symptomRatings
        var adherence = first.medicationAdherence

        for log in logs.dropFirst() {
            mood = log.mood ?? mood
            painLevel = log.painLevel ?? painLevel
            energyLevel = log.energyLevel ?? energyLevel
            waterIntake = log.waterIntake ?? waterIntake
            weather = log.weather ?? weather
            meals = unique(meals + log.meals)
            activities = unique(activities + log.activities)
            medications = unique(medications + log.medicationsTaken)
            if let note = log.notes, !note.isEmpty, !notes.contains(note) { notes.append(note) }
            flare = flare || log.isFlareDay
            ratings = mergeRatings(ratings + log.symptomRatings)
            adherence = mergeAdherence(adherence + log.medicationAdherence)
        }

        return DailyLog(
            id: first.id,
            date: first.date,
            dayKey: dayKey,
            mood: mood,
            painLevel: painLevel,
            energyLevel: energyLevel,
            waterIntake: waterIntake,
            meals: meals,
            activities: activities,
            medicationsTaken: medications,
            medicationAdherence: adherence,
            notes: notes.isEmpty ? nil : notes.joined(separator: "\n\n"),
            isFlareDay: flare,
            weather: weather,
            symptomRatings: ratings
        )
    }

    private func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    private func mergeRatings(_ values: [SymptomRating]) -> [SymptomRating] {
        var order: [String] = []
        var merged: [String: SymptomRating] = [:]
        for value in values {
            let key = value.symptomId > 0
                ? "id:\(value.symptomId)"
                : "name:\(value.symptomName.lowercased())"
            if merged[key] == nil { order.append(key) }
            merged[key] = value
        }
        return order.compactMap { merged[$0] }
    }

    private func mergeAdherence(_ values: [MedicationAdherence]) -> [MedicationAdherence] {
        var order: [String] = []
        var merged: [String: MedicationAdherence] = [:]
        for value in values {
            let key = value.medicationId > 0
                ? "id:\(value.medicationId)"
                : "name:\(value.medicationName.lowercased())"
            if merged[key] == nil { order.append(key) }
            merged[key] = value
        }
        return order.compactMap { merged[$0] }
    }
}

struct SymptomDisplayOrderMigration: Migration {
    var identifier: String { "symptomDisplayOrder_091826" }

    func migrate(_ db: Database) throws {
        try db.alter(table: "trackedSymptom") { table in
            table.add(column: "displayOrder", .integer).notNull().defaults(to: 0)
        }
        let rows = try Row.fetchAll(db, sql: "SELECT id FROM trackedSymptom ORDER BY id ASC")
        for (displayOrder, row) in rows.enumerated() {
            let id: Int64 = row["id"]
            try db.execute(
                sql: "UPDATE trackedSymptom SET displayOrder = ? WHERE id = ?",
                arguments: [displayOrder, id]
            )
        }
        try db.create(
            index: "trackedSymptom_displayOrder",
            on: "trackedSymptom",
            columns: ["displayOrder", "id"]
        )
    }
}

struct AdvancedInsightsPersistenceMigration: Migration {
    var identifier: String { "advancedInsightsPersistence_071826" }

    func migrate(_ db: Database) throws {
        try db.create(table: "insightFeedback") { table in
            table.column("insightID", .text).primaryKey()
            table.column("rating", .text)
            table.column("isSaved", .boolean).notNull().defaults(to: false)
            table.column("dismissedUntil", .datetime)
            table.column("createdAt", .datetime).notNull()
            table.column("updatedAt", .datetime).notNull()
        }
        try db.create(index: "insightFeedback_saved", on: "insightFeedback", columns: ["isSaved", "updatedAt"])

        try db.create(table: "savedHypothesis") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("title", .text).notNull()
            table.column("factorMetricID", .text).notNull()
            table.column("outcomeMetricID", .text).notNull()
            table.column("notes", .text).notNull().defaults(to: "")
            table.column("reviewIntervalDays", .integer).notNull().defaults(to: 7)
            table.column("lastReviewedAt", .datetime)
            table.column("createdAt", .datetime).notNull()
            table.column("updatedAt", .datetime).notNull()
        }
        try db.create(index: "savedHypothesis_updatedAt", on: "savedHypothesis", columns: ["updatedAt"])
    }
}

struct SavedAnalysisMigration: Migration {
    var identifier: String { "savedAnalysis_071826" }

    func migrate(_ db: Database) throws {
        try db.create(table: "savedAnalysis") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("title", .text).notNull()
            table.column("factorMetricID", .text).notNull()
            table.column("outcomeMetricID", .text).notNull()
            table.column("rangePolicy", .text).notNull()
            table.column("method", .text)
            table.column("lagDays", .integer).notNull().defaults(to: 0)
            table.column("filtersJSON", .text).notNull().defaults(to: "{}")
            table.column("displayOrder", .integer).notNull().defaults(to: 0)
            table.column("createdAt", .datetime).notNull()
            table.column("updatedAt", .datetime).notNull()
        }
        try db.create(index: "savedAnalysis_displayOrder", on: "savedAnalysis", columns: ["displayOrder", "id"])
    }
}

/// The initial database migration that creates the core tables
struct InitialMigration: Migration {
    var identifier: String {
        return "initial"
    }
    
    func migrate(_ db: Database) throws {
        // Create DailyLog table
        try db.create(table: "dailyLog") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("date", .date).notNull()
            t.column("mood", .integer)
            t.column("painLevel", .integer)
            t.column("energyLevel", .integer)
            t.column("meals", .text).notNull()
            t.column("activities", .text).notNull()
            t.column("medicationsTaken", .text).notNull()
            t.column("notes", .text)
            t.column("isFlareDay", .boolean).notNull()
            t.column("symptomRatingsJSON", .text).notNull()
        }
        
        // Create TrackedSymptom table
        try db.create(table: "trackedSymptom") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("name", .text).notNull()
        }
    }
}

/// The migration for the user settings table
struct UserSettingsMigration: Migration {
    var identifier: String {
        return "userSettings_061825"
    }
    
    func migrate(_ db: Database) throws {
        try db.create(table: "userSettings") { t in
            t.column("id", .integer).primaryKey().defaults(to: 1)
            t.column("trackMood", .boolean).notNull().defaults(to: true)
            t.column("trackPain", .boolean).notNull().defaults(to: true)
            t.column("trackEnergy", .boolean).notNull().defaults(to: false)
            t.column("trackSymptoms", .boolean).notNull().defaults(to: true)
            t.column("trackMeals", .boolean).notNull().defaults(to: false)
            t.column("trackActivities", .boolean).notNull().defaults(to: false)
            t.column("trackMeds", .boolean).notNull().defaults(to: false)
            t.column("showFlareToggle", .boolean).notNull().defaults(to: true)
        }

        try db.execute(sql: """
            INSERT INTO userSettings (id, trackMood, trackPain, trackEnergy, trackSymptoms, trackMeals, trackActivities, trackMeds, showFlareToggle)
            VALUES (1, 1, 1, 0, 1, 0, 0, 0, 1)
        """)
    }
}

/// Migration to add symptom IDs to existing symptom ratings
struct SymptomIdMigration: Migration {
    var identifier: String {
        return "symptomId_062725"
    }
    
    func migrate(_ db: Database) throws {
        // Get all tracked symptoms to create a name-to-ID mapping
        let trackedSymptoms = try TrackedSymptom.fetchAll(db)
        let symptomNameToId = Dictionary(uniqueKeysWithValues: trackedSymptoms.map { ($0.name, $0.id ?? 0) })
        
        // Get all daily logs  
        let logs = try Row.fetchAll(db, sql: "SELECT id, symptomRatingsJSON FROM dailyLog").map { row in
            (id: row["id"] as Int64, symptomRatingsJSON: row["symptomRatingsJSON"] as String)
        }
        
        // Helper struct for legacy symptom rating (without ID)
        struct LegacySymptomRating: Codable {
            var symptomName: String
            var rating: Int
        }
        
        // Helper struct for new symptom rating (with ID)
        struct NewSymptomRating: Codable {
            var symptomId: Int64
            var symptomName: String
            var rating: Int
        }
        
        // Update each log's symptom ratings JSON
        for log in logs {
            guard let jsonData = log.symptomRatingsJSON.data(using: String.Encoding.utf8),
                  let legacyRatings = try? JSONDecoder().decode([LegacySymptomRating].self, from: jsonData) else {
                continue
            }
            
            // Convert legacy ratings to new format with IDs
            let newRatings = legacyRatings.map { legacyRating in
                NewSymptomRating(
                    symptomId: symptomNameToId[legacyRating.symptomName] ?? 0,
                    symptomName: legacyRating.symptomName,
                    rating: legacyRating.rating
                )
            }
            
            // Encode the new ratings back to JSON
            if let newJsonData = try? JSONEncoder().encode(newRatings),
               let newJsonString = String(data: newJsonData, encoding: .utf8) {
                try db.execute(sql: "UPDATE dailyLog SET symptomRatingsJSON = ? WHERE id = ?", 
                             arguments: [newJsonString, log.id])
            }
        }
    }
}

/// Migration to add weather field to DailyLog table
struct WeatherFieldMigration: Migration {
    var identifier: String {
        return "weatherField_122924"
    }
    
    func migrate(_ db: Database) throws {
        try db.alter(table: "dailyLog") { t in
            t.add(column: "weather", .text)
        }
    }
}

/// Migration to add weather tracking setting to UserSettings table
struct WeatherSettingMigration: Migration {
    var identifier: String {
        return "weatherSetting_122924"
    }
    
    func migrate(_ db: Database) throws {
        try db.alter(table: "userSettings") { t in
            t.add(column: "trackWeather", .boolean).notNull().defaults(to: true)
        }
    }
}

/// Migration to add medication tracking tables
struct MedicationTrackingMigration: Migration {
    var identifier: String {
        return "medicationTracking_123024"
    }
    
    func migrate(_ db: Database) throws {
        // Create TrackedMedication table
        try db.create(table: "trackedMedication") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("name", .text).notNull()
            t.column("dosage", .text).notNull()
            t.column("instructions", .text).notNull()
            t.column("isAsNeeded", .boolean).notNull().defaults(to: false)
        }
        
        // Create MedicationHistoryEntry table
        try db.create(table: "medicationHistoryEntry") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("medicationId", .integer).notNull()
            t.column("medicationName", .text).notNull()
            t.column("changeType", .text).notNull()
            t.column("changeDate", .date).notNull()
            t.column("oldValue", .text)
            t.column("newValue", .text)
            t.column("notes", .text)
        }
        
        // Add medicationAdherenceJSON column to DailyLog table
        try db.alter(table: "dailyLog") { t in
            t.add(column: "medicationAdherenceJSON", .text).notNull().defaults(to: "[]")
        }
    }
}

/// Migration to add notes tracking setting to UserSettings table
struct NotesTrackingMigration: Migration {
    var identifier: String {
        return "notesTracking_010725"
    }
    
    func migrate(_ db: Database) throws {
        try db.alter(table: "userSettings") { t in
            t.add(column: "trackNotes", .boolean).notNull().defaults(to: false)
        }
    }
}

/// Migration to add bowel movement tracking setting to UserSettings table
struct BowelMovementSettingMigration: Migration {
    var identifier: String {
        return "bowelMovementSetting_081925"
    }
    
    func migrate(_ db: Database) throws {
        try db.alter(table: "userSettings") { t in
            t.add(column: "trackBowelMovements", .boolean).notNull().defaults(to: false)
        }
    }
}

/// Migration to create BowelMovement table
struct BowelMovementTableMigration: Migration {
    var identifier: String {
        return "bowelMovementTable_081925"
    }

    func migrate(_ db: Database) throws {
        try db.create(table: "bowelMovement") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("type", .double).notNull()
            t.column("date", .date).notNull()
            t.column("notes", .text)
        }
    }
}

/// Migration to add isBinary field to symptoms
struct BinarySymptomMigration: Migration {
    var identifier: String {
        return "binarySymptom_120325"
    }

    func migrate(_ db: Database) throws {
        // Add isBinary column to TrackedSymptom table
        try db.alter(table: "trackedSymptom") { t in
            t.add(column: "isBinary", .boolean).notNull().defaults(to: false)
        }
    }
}

// Extension to help with JSON encoding/decoding
extension Data {
    func toJSONString() -> String {
        return String(data: self, encoding: .utf8) ?? "{}"
    }
}

/// Migration to create FoodEntry and ActivityEntry tables
struct FoodActivityTablesMigration: Migration {
    var identifier: String {
        return "foodActivityTables_012725"
    }

    func migrate(_ db: Database) throws {
        // Create FoodEntry table
        try db.create(table: "foodEntry") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("name", .text).notNull()
            t.column("category", .text).notNull()
            t.column("date", .datetime).notNull()
            t.column("icon", .text)
            t.column("notes", .text)
            t.column("isFavorite", .boolean).notNull().defaults(to: false)
        }

        // Create ActivityEntry table
        try db.create(table: "activityEntry") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("name", .text).notNull()
            t.column("category", .text).notNull()
            t.column("date", .datetime).notNull()
            t.column("duration", .integer)
            t.column("intensity", .text)
            t.column("icon", .text)
            t.column("notes", .text)
            t.column("isFavorite", .boolean).notNull().defaults(to: false)
        }

        // Create indexes for efficient date-based queries
        try db.create(index: "foodEntry_date", on: "foodEntry", columns: ["date"])
        try db.create(index: "activityEntry_date", on: "activityEntry", columns: ["date"])
    }
}

/// Migration to convert existing meals/activities string arrays to new entry tables
struct FoodActivityDataMigration: Migration {
    var identifier: String {
        return "foodActivityData_012725"
    }

    func migrate(_ db: Database) throws {
        // Get all daily logs with meals or activities
        let logs = try Row.fetchAll(db, sql: """
            SELECT id, date, meals, activities FROM dailyLog
            WHERE meals != '[]' OR activities != '[]'
        """)

        for log in logs {
            let logDate: Date = log["date"]
            let mealsJSON: String = log["meals"]
            let activitiesJSON: String = log["activities"]

            // Parse meals JSON array
            if let mealsData = mealsJSON.data(using: .utf8),
               let meals = try? JSONDecoder().decode([String].self, from: mealsData) {
                for meal in meals {
                    // Infer category based on common meal names
                    let category = inferMealCategory(from: meal)

                    try db.execute(sql: """
                        INSERT INTO foodEntry (name, category, date, isFavorite)
                        VALUES (?, ?, ?, 0)
                    """, arguments: [meal, category.rawValue, logDate])
                }
            }

            // Parse activities JSON array
            if let activitiesData = activitiesJSON.data(using: .utf8),
               let activities = try? JSONDecoder().decode([String].self, from: activitiesData) {
                for activity in activities {
                    // Infer category based on common activity names
                    let category = inferActivityCategory(from: activity)

                    try db.execute(sql: """
                        INSERT INTO activityEntry (name, category, date, isFavorite)
                        VALUES (?, ?, ?, 0)
                    """, arguments: [activity, category.rawValue, logDate])
                }
            }
        }
    }

    /// Infers the meal category based on the meal name
    private func inferMealCategory(from name: String) -> MealCategory {
        let lowercased = name.lowercased()

        // Check for explicit meal type names
        if lowercased.contains("breakfast") || lowercased.contains("cereal") ||
            lowercased.contains("oatmeal") || lowercased.contains("pancake") ||
            lowercased.contains("waffle") || lowercased.contains("eggs") {
            return .breakfast
        }

        if lowercased.contains("lunch") || lowercased.contains("sandwich") ||
            lowercased.contains("wrap") || lowercased.contains("salad") {
            return .lunch
        }

        if lowercased.contains("dinner") || lowercased.contains("supper") {
            return .dinner
        }

        if lowercased.contains("snack") || lowercased.contains("chips") ||
            lowercased.contains("cookie") || lowercased.contains("fruit") ||
            lowercased.contains("nuts") || lowercased.contains("candy") ||
            lowercased.contains("chocolate") {
            return .snack
        }

        if lowercased.contains("coffee") || lowercased.contains("tea") ||
            lowercased.contains("water") || lowercased.contains("juice") ||
            lowercased.contains("soda") || lowercased.contains("smoothie") ||
            lowercased.contains("milk") || lowercased.contains("drink") {
            return .beverage
        }

        // Default to snack for unrecognized items
        return .snack
    }

    /// Infers the activity category based on the activity name
    private func inferActivityCategory(from name: String) -> ActivityCategory {
        let lowercased = name.lowercased()

        // Exercise activities
        if lowercased.contains("run") || lowercased.contains("walk") ||
            lowercased.contains("gym") || lowercased.contains("workout") ||
            lowercased.contains("swim") || lowercased.contains("cycling") ||
            lowercased.contains("bike") || lowercased.contains("hike") ||
            lowercased.contains("jog") || lowercased.contains("exercise") ||
            lowercased.contains("lift") || lowercased.contains("cardio") ||
            lowercased.contains("sport") || lowercased.contains("tennis") ||
            lowercased.contains("basketball") || lowercased.contains("soccer") ||
            lowercased.contains("football") || lowercased.contains("dance") {
            return .exercise
        }

        // Wellness activities
        if lowercased.contains("yoga") || lowercased.contains("meditat") ||
            lowercased.contains("stretch") || lowercased.contains("relax") ||
            lowercased.contains("therapy") || lowercased.contains("massage") ||
            lowercased.contains("spa") || lowercased.contains("mindful") {
            return .wellness
        }

        // Social activities
        if lowercased.contains("friend") || lowercased.contains("family") ||
            lowercased.contains("party") || lowercased.contains("dinner") ||
            lowercased.contains("lunch") || lowercased.contains("meeting") ||
            lowercased.contains("visit") || lowercased.contains("hangout") ||
            lowercased.contains("date") || lowercased.contains("call") {
            return .social
        }

        // Chores/household activities
        if lowercased.contains("clean") || lowercased.contains("laundry") ||
            lowercased.contains("cook") || lowercased.contains("shop") ||
            lowercased.contains("grocery") || lowercased.contains("errand") ||
            lowercased.contains("chore") || lowercased.contains("dishes") ||
            lowercased.contains("vacuum") || lowercased.contains("organizing") {
            return .chores
        }

        // Rest activities
        if lowercased.contains("rest") || lowercased.contains("nap") ||
            lowercased.contains("sleep") || lowercased.contains("relax") ||
            lowercased.contains("tv") || lowercased.contains("movie") ||
            lowercased.contains("reading") || lowercased.contains("read") {
            return .rest
        }

        // Default to other for unrecognized activities
        return .other
    }
}

/// Migration to create Cycle table for period tracking
struct CycleTableMigration: Migration {
    var identifier: String {
        return "cycleTable_020126"
    }

    func migrate(_ db: Database) throws {
        try db.create(table: "cycle") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("date", .date).notNull()
            t.column("flow", .text).notNull()
            t.column("isStartOfCycle", .boolean).notNull().defaults(to: false)
            t.column("hasCramps", .boolean).notNull().defaults(to: false)
        }

        // Create index for efficient date-based queries
        try db.create(index: "cycle_date", on: "cycle", columns: ["date"])
    }
}

/// Migration to add cycle tracking setting to UserSettings table
struct CycleSettingMigration: Migration {
    var identifier: String {
        return "cycleSetting_020126"
    }

    func migrate(_ db: Database) throws {
        try db.alter(table: "userSettings") { t in
            t.add(column: "trackCycle", .boolean).notNull().defaults(to: false)
        }
    }
}

/// Adds opt-in daily hydration tracking in fluid ounces.
struct HydrationMigration: Migration {
    var identifier: String { "hydration_071726" }

    func migrate(_ db: Database) throws {
        try db.alter(table: "dailyLog") { t in
            t.add(column: "waterIntake", .integer)
        }
        try db.alter(table: "userSettings") { t in
            t.add(column: "trackHydration", .boolean).notNull().defaults(to: false)
        }
    }
}

/// Enables debounced automatic daily-log saves by default.
struct AutoSaveSettingMigration: Migration {
    var identifier: String { "autoSaveSetting_071726" }

    func migrate(_ db: Database) throws {
        try db.alter(table: "userSettings") { t in
            t.add(column: "autoSaveEnabled", .boolean).notNull().defaults(to: true)
        }
    }
}

/// Adds durable identities and compatibility aliases for dynamic analytics metrics.
struct StableDynamicMetricIdentityMigration: Migration {
    var identifier: String { "stableDynamicMetricIdentity_071826" }

    func migrate(_ db: Database) throws {
        try db.create(table: "dynamicMetricIdentity") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("family", .text).notNull()
            t.column("displayName", .text).notNull()
            t.column("normalizedName", .text).notNull()
            t.column("isActive", .boolean).notNull().defaults(to: true)
            t.column("createdAt", .datetime).notNull()
            t.uniqueKey(["family", "normalizedName"])
        }
        try db.create(table: "metricIdentityAlias") { t in
            t.column("aliasID", .text).notNull()
            t.column("canonicalID", .text).notNull()
            t.column("sourceName", .text).notNull()
            t.primaryKey(["aliasID", "canonicalID"])
        }
        try db.alter(table: "foodEntry") { t in
            t.add(column: "analyticsIdentityID", .integer)
                .references("dynamicMetricIdentity", onDelete: .setNull)
        }
        try db.alter(table: "activityEntry") { t in
            t.add(column: "analyticsIdentityID", .integer)
                .references("dynamicMetricIdentity", onDelete: .setNull)
        }
        try db.create(index: "foodEntry_analyticsIdentityID", on: "foodEntry", columns: ["analyticsIdentityID"])
        try db.create(index: "activityEntry_analyticsIdentityID", on: "activityEntry", columns: ["analyticsIdentityID"])

        try migrateEventIdentities(family: .meal, table: "foodEntry", db: db)
        try migrateEventIdentities(family: .activity, table: "activityEntry", db: db)

        for symptom in try TrackedSymptom.fetchAll(db) {
            guard let id = symptom.id else { continue }
            try DynamicMetricIdentityStore.registerAlias(family: .symptom, sourceID: id, name: symptom.name, in: db)
        }
        for medication in try TrackedMedication.fetchAll(db) {
            guard let id = medication.id else { continue }
            try DynamicMetricIdentityStore.registerAlias(family: .medication, sourceID: id, name: medication.name, in: db)
        }
        for log in try DailyLog.fetchAll(db) {
            for rating in log.symptomRatings where rating.symptomId > 0 {
                try DynamicMetricIdentityStore.registerAlias(
                    family: .symptom,
                    sourceID: rating.symptomId,
                    name: rating.symptomName,
                    in: db
                )
            }
            for adherence in log.medicationAdherence where adherence.medicationId > 0 {
                try DynamicMetricIdentityStore.registerAlias(
                    family: .medication,
                    sourceID: adherence.medicationId,
                    name: adherence.medicationName,
                    in: db
                )
            }
        }
    }

    private func migrateEventIdentities(
        family: DynamicMetricFamily,
        table: String,
        db: Database
    ) throws {
        let rows = try Row.fetchAll(
            db,
            sql: "SELECT name FROM \(table) GROUP BY lower(trim(name)) ORDER BY min(id)"
        )
        for row in rows {
            let name: String = row["name"]
            let id = try DynamicMetricIdentityStore.resolveID(family: family, name: name, in: db)
            try db.execute(
                sql: "UPDATE \(table) SET analyticsIdentityID = ? WHERE lower(trim(name)) = ?",
                arguments: [id, DynamicMetricIdentityStore.normalize(name)]
            )
        }
    }
}

struct CycleObservationsMigration: Migration {
    var identifier: String { "cycleObservations_112226" }
    func migrate(_ db: Database) throws {
        try db.alter(table: "cycle") { table in
            table.add(column: "fertilitySigns", .boolean)
            table.add(column: "ovulation", .boolean)
        }
    }
}

struct CustomMetricsMigration: Migration {
    var identifier: String { "customDailyMetrics_112226" }
    func migrate(_ db: Database) throws {
        try db.alter(table: "userSettings") { $0.add(column: "trackCustomMetrics", .boolean).notNull().defaults(to: false) }
        try db.create(table: "customMetricDefinition") { t in
            t.primaryKey("id", .text)
            t.column("name", .text).notNull()
            t.column("kind", .text).notNull()
            t.column("unit", .text).notNull()
            t.column("precision", .integer).notNull()
            t.column("ratingMin", .integer).notNull()
            t.column("ratingMax", .integer).notNull()
            t.column("icon", .text).notNull()
            t.column("colorHex", .text).notNull()
            t.column("displayOrder", .integer).notNull()
            t.column("isEnabled", .boolean).notNull()
            t.column("archivedAt", .datetime)
            t.column("createdAt", .datetime).notNull()
        }
        try db.create(table: "customDailyValue") { t in
            t.column("metricID", .text).notNull().references("customMetricDefinition", onDelete: .restrict)
            t.column("dayKey", .text).notNull()
            t.column("numberValue", .double)
            t.column("booleanValue", .boolean)
            t.column("durationMinutes", .integer)
            t.column("createdAt", .datetime).notNull()
            t.column("updatedAt", .datetime).notNull()
            t.primaryKey(["metricID", "dayKey"])
            t.check(sql: "(numberValue IS NOT NULL) + (booleanValue IS NOT NULL) + (durationMinutes IS NOT NULL) = 1")
            t.check(sql: "booleanValue IS NULL OR booleanValue IN (0, 1)")
            t.check(sql: "durationMinutes IS NULL OR durationMinutes >= 0")
        }
        try db.create(index: "customDailyValue_day", on: "customDailyValue", columns: ["dayKey"])
    }
}

struct CustomMetricMeasurementLockMigration: Migration {
    var identifier: String { "customMetricMeasurementLock_112226" }
    func migrate(_ db: Database) throws {
        try db.alter(table: "customMetricDefinition") { t in
            t.add(column: "hasRecordedValues", .boolean).notNull().defaults(to: false)
        }
        try db.execute(sql: "UPDATE customMetricDefinition SET hasRecordedValues = 1 WHERE id IN (SELECT DISTINCT metricID FROM customDailyValue)")
    }
}

struct SleepTrackingMigration: Migration {
    var identifier: String { "sleepTracking_112426" }
    func migrate(_ db: Database) throws {
        try db.alter(table: "dailyLog") { $0.add(column: "sleepJSON", .text) }
        try db.alter(table: "userSettings") { $0.add(column: "trackSleep", .boolean).notNull().defaults(to: false) }
    }
}

/// Adds a stop-tracking flag. Existing rows stay active via the column default.
/// This does not rewrite medication rows or any daily log.
struct MedicationActiveStateMigration: Migration {
    var identifier: String { "trackedMedicationIsActive_112926" }

    func migrate(_ db: Database) throws {
        try db.alter(table: "trackedMedication") { table in
            table.add(column: "isActive", .boolean).notNull().defaults(to: true)
        }
    }
}

/// Remembers the order medications are shown in. Existing rows keep the order
/// they already had, which is ascending id. Daily logs are not touched.
struct MedicationSortOrderMigration: Migration {
    var identifier: String { "trackedMedicationSortOrder_112926" }

    func migrate(_ db: Database) throws {
        try db.alter(table: "trackedMedication") { table in
            table.add(column: "sortOrder", .integer).notNull().defaults(to: 0)
        }
        let rows = try Row.fetchAll(db, sql: "SELECT id FROM trackedMedication ORDER BY id ASC")
        for (sortOrder, row) in rows.enumerated() {
            let id: Int64 = row["id"]
            try db.execute(
                sql: "UPDATE trackedMedication SET sortOrder = ? WHERE id = ?",
                arguments: [sortOrder, id]
            )
        }
    }
}
