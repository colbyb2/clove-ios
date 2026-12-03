#if DEBUG
import Foundation
import GRDB

// MARK: - Scenario database writer
//
// Writes a simulated timeline the same way production does. Every record goes through the same
// helpers the repositories use (`DynamicMetricIdentityStore`, `registerAlias`, `validateSleep`,
// `ActivityCategoryDefinition.presets`), so analytics identities and aliases match real data.
// The caller wraps this in one `write` transaction, so a failure leaves the database untouched.

enum ScenarioWriter {
    /// Tables replace-all clears. This is the restore set in `CloveArchiveManager.clearRestorableTables`
    /// minus `userSettings`, which is updated in place. Deletion order keeps references valid.
    static let clearedTables = [
        "customDailyValue", "customMetricDefinition",
        "foodEntry", "activityEntry", "pacingPlanItem", "activityCategory", "metricIdentityAlias", "dynamicMetricIdentity",
        "dailyLog", "medicationHistoryEntry", "trackedMedication", "trackedSymptom",
        "bowelMovement", "cycle", "savedAnalysis", "insightFeedback", "savedHypothesis",
    ]

    static func write(
        _ output: ScenarioSimulation.Output,
        scenario: DevScenario,
        calendar: Calendar,
        in db: Database
    ) throws -> DevGenerationSummary {
        var summary = DevGenerationSummary()
        summary.plantedRelationships = output.appliedRelationships.map(\.summary)

        let tracking = scenario.tracking
        try applySettings(tracking, in: db)

        guard let first = output.days.first, let last = output.days.last else { return summary }

        let skippedDayKeys: Set<String>
        switch scenario.writeMode {
        case .replaceAll:
            try clearTables(in: db)
            skippedDayKeys = []
        case .mergeKeepExisting:
            skippedDayKeys = try existingDayKeys(from: first.dayKey, to: last.dayKey, in: db)
        }
        let isMerging = scenario.writeMode == .mergeKeepExisting

        let symptomIDs = try writeSymptoms(scenario.symptoms, merging: isMerging, in: db)
        let medicationIDs = try writeMedications(
            scenario.medications,
            merging: isMerging,
            dayDate: { index in dayDate(index, days: output.days, first: first.date, calendar: calendar) },
            in: db
        )

        for day in output.days where day.logged && !skippedDayKeys.contains(day.dayKey) {
            try writeDay(
                day,
                tracking: tracking,
                symptomIDs: symptomIDs,
                medicationIDs: medicationIDs,
                calendar: calendar,
                summary: &summary,
                in: db
            )
        }
        summary.symptoms = tracking.symptoms ? symptomIDs.count : 0
        summary.medications = tracking.medications ? medicationIDs.count : 0
        return summary
    }

    // MARK: Settings

    static func applySettings(_ tracking: DevTrackingOptions, in db: Database) throws {
        var settings = try UserSettings.fetchOne(db) ?? UserSettings.default
        settings.id = 1
        settings.trackMood = tracking.mood
        settings.trackPain = tracking.pain
        settings.trackEnergy = tracking.energy
        settings.trackSymptoms = tracking.symptoms
        settings.trackMeds = tracking.medications
        settings.trackSleep = tracking.sleep
        settings.trackHydration = tracking.hydration
        settings.trackMeals = tracking.meals
        settings.trackActivities = tracking.activities
        settings.trackWeather = tracking.weather
        settings.trackNotes = tracking.notes
        settings.showFlareToggle = tracking.flareToggle
        settings.trackBowelMovements = tracking.bowelMovements
        settings.trackCycle = tracking.cycle
        try settings.save(db)
    }

    // MARK: Replace-all clearing and merge lookup

    static func clearTables(in db: Database) throws {
        for table in clearedTables {
            try db.execute(sql: "DELETE FROM \(table)")
        }
        // Restore always re-seeds the built-in categories, because activity entries reference them.
        for preset in ActivityCategoryDefinition.presets {
            try preset.insert(db)
        }
    }

    static func existingDayKeys(from firstKey: String, to lastKey: String, in db: Database) throws -> Set<String> {
        Set(try String.fetchAll(
            db,
            sql: "SELECT dayKey FROM dailyLog WHERE dayKey BETWEEN ? AND ?",
            arguments: [firstKey, lastKey]
        ))
    }

    // MARK: Symptoms and medications

    /// Returns the inserted or matched symptom id for each spec, in spec order.
    static func writeSymptoms(
        _ specs: [DevSymptomSpec],
        merging: Bool,
        in db: Database
    ) throws -> [Int64] {
        let existing = try merging ? TrackedSymptom.fetchAll(db) : []
        var nextOrder = (try Int.fetchOne(db, sql: "SELECT MAX(displayOrder) FROM trackedSymptom") ?? -1) + 1
        var ids: [Int64] = []

        for (index, spec) in specs.enumerated() {
            let key = normalizedName(spec.name)
            if merging {
                if let match = existing.first(where: { $0.isActive && normalizedName($0.name) == key }), let id = match.id {
                    ids.append(id)
                    continue
                }
                if let inactive = existing.first(where: { !$0.isActive && normalizedName($0.name) == key }), let id = inactive.id {
                    try db.execute(sql: "UPDATE trackedSymptom SET isActive = 1 WHERE id = ?", arguments: [id])
                    try DynamicMetricIdentityStore.registerAlias(family: .symptom, sourceID: id, name: spec.name, in: db)
                    ids.append(id)
                    continue
                }
            }

            let row = TrackedSymptom(
                name: spec.name,
                isBinary: spec.isBinary,
                displayOrder: merging ? nextOrder : index,
                isActive: true
            )
            nextOrder += 1
            try row.insert(db)
            let id = row.id ?? db.lastInsertedRowID
            try DynamicMetricIdentityStore.registerAlias(family: .symptom, sourceID: id, name: spec.name, in: db)
            ids.append(id)
        }
        return ids
    }

    /// Returns the inserted or matched medication id for each spec, in spec order. History rows
    /// mirror `MedicationRepository`: "added" when tracking starts, "stopped" when it ends.
    static func writeMedications(
        _ specs: [DevMedicationSpec],
        merging: Bool,
        dayDate: (Int) -> Date,
        in db: Database
    ) throws -> [Int64] {
        let existing = try merging ? TrackedMedication.fetchAll(db) : []
        var nextOrder = (try Int.fetchOne(db, sql: "SELECT COALESCE(MAX(sortOrder), -1) FROM trackedMedication") ?? -1) + 1
        var ids: [Int64] = []

        for (index, spec) in specs.enumerated() {
            let key = normalizedName(spec.name)
            if merging, let match = existing.first(where: { normalizedName($0.name) == key }), let id = match.id {
                ids.append(id)
                continue
            }

            let row = TrackedMedication(
                name: spec.name,
                dosage: spec.dosage,
                instructions: "",
                isAsNeeded: spec.isAsNeeded,
                isActive: spec.stopDay == nil,
                sortOrder: merging ? nextOrder : index
            )
            nextOrder += 1
            try row.insert(db)
            let id = row.id ?? db.lastInsertedRowID
            try DynamicMetricIdentityStore.registerAlias(family: .medication, sourceID: id, name: spec.name, in: db)

            let added = MedicationHistoryEntry(
                medicationId: id,
                medicationName: spec.name,
                changeType: "added",
                changeDate: dayDate(spec.startDay),
                oldValue: nil,
                newValue: spec.name
            )
            try added.insert(db)

            if let stopDay = spec.stopDay {
                let stopped = MedicationHistoryEntry(
                    medicationId: id,
                    medicationName: spec.name,
                    changeType: "stopped",
                    changeDate: dayDate(stopDay),
                    oldValue: "active",
                    newValue: "stopped",
                    notes: "Stopped tracking"
                )
                try stopped.insert(db)
            }
            ids.append(id)
        }
        return ids
    }

    // MARK: Per-day records

    static func writeDay(
        _ day: SimulatedDay,
        tracking: DevTrackingOptions,
        symptomIDs: [Int64],
        medicationIDs: [Int64],
        calendar: Calendar,
        summary: inout DevGenerationSummary,
        in db: Database
    ) throws {
        let adherence = medicationAdherence(for: day, medicationIDs: medicationIDs)
        let ratings = day.symptoms.map { symptom in
            SymptomRating(
                symptomId: symptomIDs[symptom.specIndex],
                symptomName: symptom.name,
                rating: symptom.rating,
                isBinary: symptom.isBinary
            )
        }
        let mealsInOrder = day.foods.sorted { $0.minuteOfDay < $1.minuteOfDay }

        let log = DailyLog(
            date: day.date,
            dayKey: day.dayKey,
            mood: tracking.mood ? day.moodRating : nil,
            painLevel: tracking.pain ? day.painRating : nil,
            energyLevel: tracking.energy ? day.energyRating : nil,
            waterIntake: tracking.hydration ? day.waterOunces : nil,
            meals: tracking.meals ? mealsInOrder.map(\.name) : [],
            activities: tracking.activities ? day.activities.map(\.name) : [],
            medicationsTaken: tracking.medications ? adherence.filter(\.wasTaken).map(\.medicationName) : [],
            medicationAdherence: tracking.medications ? adherence : [],
            notes: tracking.notes ? day.note : nil,
            isFlareDay: tracking.flareToggle && day.isFlare,
            weather: tracking.weather ? day.weather : nil,
            symptomRatings: tracking.symptoms ? ratings : [],
            sleep: tracking.sleep ? sleepPeriod(for: day, calendar: calendar) : nil
        )
        try log.validateSleep()
        try log.upsert(db)
        summary.loggedDays += 1

        if tracking.meals {
            for food in mealsInOrder {
                let identityID = try DynamicMetricIdentityStore.resolveID(family: .meal, name: food.name, in: db)
                let entry = FoodEntry(
                    analyticsIdentityID: identityID,
                    name: food.name,
                    category: food.category,
                    date: timestamp(on: day.date, minuteOfDay: food.minuteOfDay, calendar: calendar)
                )
                try entry.insert(db)
                summary.foodEntries += 1
            }
        }

        if tracking.activities {
            for activity in day.activities {
                let identityID = try DynamicMetricIdentityStore.resolveID(family: .activity, name: activity.name, in: db)
                let entry = ActivityEntry(
                    analyticsIdentityID: identityID,
                    name: activity.name,
                    category: activity.category,
                    categoryID: activity.category.rawValue,
                    date: timestamp(on: day.date, minuteOfDay: activity.minuteOfDay, calendar: calendar),
                    duration: activity.durationMinutes,
                    intensity: activity.intensity
                )
                try entry.insert(db)
                summary.activityEntries += 1
            }
        }

        if tracking.bowelMovements {
            for movement in day.bowelMovements {
                let row = BowelMovement(
                    type: Double(movement.bristolType),
                    date: timestamp(on: day.date, minuteOfDay: movement.minuteOfDay, calendar: calendar)
                )
                try row.insert(db)
                summary.bowelMovements += 1
            }
        }

        if tracking.cycle, let flow = day.cycleFlow {
            let row = Cycle(
                date: day.date,
                flow: flow,
                isStartOfCycle: day.isCycleStart,
                isEndOfCycle: false,
                hasCramps: false
            )
            try row.insert(db)
            summary.cycleDays += 1
        }
    }

    /// Scheduled doses for every active medication, plus as-needed doses only when taken,
    /// matching what the Today screen stores.
    static func medicationAdherence(for day: SimulatedDay, medicationIDs: [Int64]) -> [MedicationAdherence] {
        let scheduled = day.scheduledMedications.map { dose in
            MedicationAdherence(
                medicationId: medicationIDs[dose.specIndex],
                medicationName: dose.name,
                wasTaken: dose.wasTaken,
                isAsNeeded: false
            )
        }
        let asNeeded = day.asNeededMedications.map { dose in
            MedicationAdherence(
                medicationId: medicationIDs[dose.specIndex],
                medicationName: dose.name,
                wasTaken: true,
                isAsNeeded: true
            )
        }
        return scheduled + asNeeded
    }

    // MARK: Timestamps

    /// Sleep for the night before `day`. Uses the production clock-time factory and falls back to
    /// direct date arithmetic only where the wall-clock time does not exist (DST gaps).
    static func sleepPeriod(for day: SimulatedDay, calendar: Calendar) -> SleepPeriod {
        let durationMinutes = day.sleepMinutes
        let bedClock = day.bedtimeMinuteOfDay
        let wakeClock = (bedClock + durationMinutes) % (24 * 60)
        if let period = try? SleepPeriod.fromTimes(
            wakeDay: day.date,
            bedtimeHour: bedClock / 60,
            bedtimeMinute: bedClock % 60,
            wakeHour: wakeClock / 60,
            wakeMinute: wakeClock % 60,
            timeZone: calendar.timeZone
        ) {
            return period
        }
        let previousDay = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: day.date)) ?? day.date
        let bedtime = calendar.date(bySettingHour: bedClock / 60, minute: bedClock % 60, second: 0, of: previousDay) ?? previousDay
        return SleepPeriod(
            bedtime: bedtime,
            wakeTime: bedtime.addingTimeInterval(TimeInterval(durationMinutes * 60)),
            timeZoneIdentifier: calendar.timeZone.identifier
        )
    }

    static func timestamp(on day: Date, minuteOfDay: Int, calendar: Calendar) -> Date {
        let startOfDay = calendar.startOfDay(for: day)
        let hour = minuteOfDay / 60
        let minute = minuteOfDay % 60
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: startOfDay) ?? startOfDay
    }

    /// Start-of-day date for a day index. Indices past the timeline are extrapolated from the first day.
    static func dayDate(_ index: Int, days: [SimulatedDay], first: Date, calendar: Calendar) -> Date {
        if index >= 0, index < days.count { return calendar.startOfDay(for: days[index].date) }
        return calendar.date(byAdding: .day, value: index, to: calendar.startOfDay(for: first)) ?? first
    }

    static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
#endif
