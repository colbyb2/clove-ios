#if DEBUG
import Foundation
import GRDB
import XCTest
@testable import Clove

/// Covers the dev-menu scenario engine: simulation determinism, writer invariants, merge
/// behaviour, planted relationships, and performance. Every test uses an in-memory database
/// and never touches `DatabaseManager.shared` or `UserDefaults.standard`.
final class DevScenarioEngineTests: XCTestCase {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    /// Fixed "today" for every test: 2026-06-15 12:00, local time.
    private static let today: Date = {
        var components = DateComponents()
        components.year = 2026
        components.month = 6
        components.day = 15
        components.hour = 12
        return calendar.date(from: components)!
    }()

    private var calendar: Calendar { Self.calendar }
    private var today: Date { Self.today }

    // MARK: - Helpers

    private func makeDatabase() throws -> TestDatabaseManager {
        try TestDatabaseManager()
    }

    @discardableResult
    private func apply(_ scenario: DevScenario, to database: TestDatabaseManager) throws -> DevGenerationSummary {
        try ScenarioEngine.apply(scenario, to: database, calendar: calendar, today: today)
    }

    private func logs(in database: TestDatabaseManager) throws -> [DailyLog] {
        try database.read { db in
            try DailyLog.order(Column("dayKey").asc).fetchAll(db)
        }
    }

    private func logsByDayKey(in database: TestDatabaseManager) throws -> [String: DailyLog] {
        Dictionary(uniqueKeysWithValues: try logs(in: database).map { ($0.dayKey, $0) })
    }

    private func dayKey(offsetFromStart offset: Int, scenario: DevScenario) -> String {
        let start = scenario.dateRange(calendar: calendar, today: today).lowerBound
        let date = calendar.date(byAdding: .day, value: offset, to: start)!
        return LocalDayKey.make(for: date, calendar: calendar)
    }

    private func dayKey(after key: String) -> String {
        let date = LocalDayKey.date(from: key, calendar: calendar)!
        let next = calendar.date(byAdding: .day, value: 1, to: date)!
        return LocalDayKey.make(for: next, calendar: calendar)
    }

    private func pearson(_ xs: [Double], _ ys: [Double]) -> Double {
        precondition(xs.count == ys.count && xs.count > 2)
        let n = Double(xs.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        var covariance = 0.0, varianceX = 0.0, varianceY = 0.0
        for (x, y) in zip(xs, ys) {
            covariance += (x - meanX) * (y - meanY)
            varianceX += (x - meanX) * (x - meanX)
            varianceY += (y - meanY) * (y - meanY)
        }
        return covariance / (varianceX.squareRoot() * varianceY.squareRoot())
    }

    private func mean(_ values: [Double]) -> Double {
        values.isEmpty ? .nan : values.reduce(0, +) / Double(values.count)
    }

    /// A scenario with everything on, for writer tests that need full coverage.
    private func fullScenario(length: Int = 120, seed: UInt64 = 0xC10FE) -> DevScenario {
        var scenario = DevScenario()
        scenario.name = "Full"
        scenario.seed = seed
        scenario.lengthDays = length
        scenario.tracking.bowelMovements = true
        scenario.tracking.cycle = true
        return scenario
    }

    // MARK: - Simulation

    func testPreviewReturnsLengthDaysAscendingEndingAtTodayMinusEndsDaysAgo() {
        var scenario = DevScenario()
        scenario.lengthDays = 120
        scenario.endsDaysAgo = 5

        let preview = ScenarioEngine.preview(scenario, calendar: calendar, today: today)

        XCTAssertEqual(preview.count, 120)
        XCTAssertEqual(zip(preview, preview.dropFirst()).filter { $0.0.date >= $0.1.date }.count, 0,
                       "Days must be strictly ascending")
        let expectedLast = calendar.date(byAdding: .day, value: -5, to: calendar.startOfDay(for: today))!
        XCTAssertEqual(preview.last?.dayKey, LocalDayKey.make(for: expectedLast, calendar: calendar))
    }

    func testSameSeedGivesIdenticalPreviewAndDifferentSeedDiffers() {
        var scenario = DevScenario()
        scenario.lengthDays = 90

        let first = ScenarioEngine.preview(scenario, calendar: calendar, today: today)
        let again = ScenarioEngine.preview(scenario, calendar: calendar, today: today)
        XCTAssertEqual(first, again)

        var other = scenario
        other.seed = 0xBEEF
        let different = ScenarioEngine.preview(other, calendar: calendar, today: today)
        XCTAssertNotEqual(first.compactMap(\.pain), different.compactMap(\.pain))
    }

    func testAddingFoodLeavesPainSeriesUnchanged() {
        var base = DevScenario()
        base.lengthDays = 120
        var withFood = base
        withFood.foods.append(DevFoodSpec(name: "Toast", category: .breakfast, frequency: 0.5))

        let before = ScenarioEngine.preview(base, calendar: calendar, today: today)
        let after = ScenarioEngine.preview(withFood, calendar: calendar, today: today)

        XCTAssertEqual(before.map(\.pain), after.map(\.pain), "A new food must not reshuffle pain")
        XCTAssertEqual(before.map(\.isFlare), after.map(\.isFlare), "A new food must not move flares")
    }

    func testPreviewMatchesWhatApplyWrites() throws {
        var scenario = DevScenario()
        scenario.lengthDays = 60
        let database = try makeDatabase()
        try apply(scenario, to: database)

        let preview = ScenarioEngine.preview(scenario, calendar: calendar, today: today)
        let written = try logsByDayKey(in: database)

        for day in preview where day.logged {
            let log = try XCTUnwrap(written[day.dayKey], "Logged preview day \(day.dayKey) must be written")
            XCTAssertEqual(day.mood, log.mood.map(Double.init))
            XCTAssertEqual(day.pain, log.painLevel.map(Double.init))
            XCTAssertEqual(day.energy, log.energyLevel.map(Double.init))
        }
    }

    func testPreviewIsFastFor730Days() {
        var scenario = DevScenario()
        scenario.lengthDays = 730

        let start = Date()
        let preview = ScenarioEngine.preview(scenario, calendar: calendar, today: today)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertEqual(preview.count, 730)
        // The spec target is ~30 ms in release. This bound is looser so Debug test runs stay stable.
        XCTAssertLessThan(elapsed, 0.5)
    }

    // MARK: - Writer (replace all)

    func testReplaceAllLogCountTracksLoggingRateOutsideGaps() throws {
        var scenario = fullScenario(length: 180)
        scenario.loggingRate = 0.9
        scenario.gapCount = 1
        let database = try makeDatabase()

        let summary = try apply(scenario, to: database)
        let days = ScenarioSimulation.run(scenario, calendar: calendar, today: today).days
        let nonGapDays = days.filter { !$0.inGap }.count
        let written = try logs(in: database).count

        XCTAssertEqual(summary.loggedDays, written)
        XCTAssertEqual(Double(written), 0.9 * Double(nonGapDays), accuracy: 12,
                       "Logged count should be within sampling tolerance of loggingRate × non-gap days")
    }

    func testNoLogsInsideGaps() throws {
        var scenario = fullScenario(length: 180)
        scenario.gapCount = 3
        let database = try makeDatabase()
        try apply(scenario, to: database)

        let gapKeys = Set(ScenarioSimulation.run(scenario, calendar: calendar, today: today).days
            .filter(\.inGap).map(\.dayKey))
        XCTAssertFalse(gapKeys.isEmpty, "Scenario should plant at least one gap")
        let written = Set(try logs(in: database).map(\.dayKey))
        XCTAssertTrue(written.isDisjoint(with: gapKeys))
    }

    func testMedicationAdherenceOnlyInsideActiveWindow() throws {
        var scenario = fullScenario(length: 120)
        scenario.medications = [
            DevMedicationSpec(name: "Low Dose Naltrexone", dosage: "4.5 mg", startDay: 30, adherence: 0.92),
            DevMedicationSpec(name: "Vitamin D", dosage: "2000 IU", startDay: 10, stopDay: 60, adherence: 0.8),
        ]
        let database = try makeDatabase()
        try apply(scenario, to: database)

        let ldnStart = dayKey(offsetFromStart: 30, scenario: scenario)
        let vitaminStart = dayKey(offsetFromStart: 10, scenario: scenario)
        let vitaminStop = dayKey(offsetFromStart: 60, scenario: scenario)

        for log in try logs(in: database) {
            for entry in log.medicationAdherence {
                if entry.medicationName == "Low Dose Naltrexone" {
                    XCTAssertGreaterThanOrEqual(log.dayKey, ldnStart, "LDN logged before its start day")
                }
                if entry.medicationName == "Vitamin D" {
                    XCTAssertGreaterThanOrEqual(log.dayKey, vitaminStart)
                    XCTAssertLessThan(log.dayKey, vitaminStop, "Vitamin D logged after it stopped")
                }
            }
        }
    }

    func testEverySymptomRatingReferencesAnInsertedSymptom() throws {
        let database = try makeDatabase()
        try apply(fullScenario(length: 90), to: database)

        let symptomIDs = Set(try database.read { db in try TrackedSymptom.fetchAll(db) }.compactMap(\.id))
        XCTAssertEqual(symptomIDs.count, DevSymptomSpec.defaults.count)
        for log in try logs(in: database) {
            for rating in log.symptomRatings {
                XCTAssertTrue(symptomIDs.contains(rating.symptomId), "Rating points at missing symptom \(rating.symptomName)")
                XCTAssertTrue((0...10).contains(rating.rating))
            }
        }
    }

    func testEveryWrittenLogPassesSleepValidation() throws {
        let database = try makeDatabase()
        try apply(fullScenario(length: 365), to: database)

        let written = try logs(in: database)
        XCTAssertFalse(written.isEmpty)
        for log in written {
            XCTAssertNoThrow(try log.validateSleep(), "Sleep invalid on \(log.dayKey)")
            XCTAssertNotNil(log.sleep, "Sleep tracking is on by default")
        }
    }

    func testTurningTrackersOffLeavesFieldsEmpty() throws {
        var scenario = fullScenario(length: 90)
        scenario.tracking = DevTrackingOptions(
            mood: false, pain: false, energy: false, symptoms: false, medications: false,
            sleep: false, hydration: false, meals: false, activities: false, weather: false,
            notes: false, flareToggle: false, bowelMovements: false, cycle: false
        )
        let database = try makeDatabase()
        let summary = try apply(scenario, to: database)

        for log in try logs(in: database) {
            XCTAssertNil(log.mood)
            XCTAssertNil(log.painLevel)
            XCTAssertNil(log.energyLevel)
            XCTAssertNil(log.waterIntake)
            XCTAssertNil(log.sleepJSON)
            XCTAssertNil(log.weather)
            XCTAssertNil(log.notes)
            XCTAssertFalse(log.isFlareDay)
            XCTAssertTrue(log.meals.isEmpty)
            XCTAssertTrue(log.activities.isEmpty)
            XCTAssertTrue(log.medicationsTaken.isEmpty)
            XCTAssertTrue(log.medicationAdherence.isEmpty)
            XCTAssertTrue(log.symptomRatings.isEmpty)
        }
        XCTAssertEqual(try database.read { try FoodEntry.fetchCount($0) }, 0)
        XCTAssertEqual(try database.read { try ActivityEntry.fetchCount($0) }, 0)
        XCTAssertEqual(try database.read { try BowelMovement.fetchCount($0) }, 0)
        XCTAssertEqual(try database.read { try Cycle.fetchCount($0) }, 0)
        XCTAssertEqual(summary.foodEntries + summary.activityEntries + summary.bowelMovements + summary.cycleDays, 0)
    }

    func testUserSettingsTogglesMatchTracking() throws {
        var scenario = DevScenario()
        scenario.lengthDays = 30
        scenario.tracking = DevTrackingOptions(
            mood: true, pain: false, energy: true, symptoms: false, medications: true,
            sleep: false, hydration: true, meals: false, activities: true, weather: false,
            notes: true, flareToggle: false, bowelMovements: true, cycle: false
        )
        let database = try makeDatabase()
        try apply(scenario, to: database)

        let settings = try XCTUnwrap(try database.read { try UserSettings.fetchOne($0) })
        XCTAssertEqual(settings.trackMood, true)
        XCTAssertEqual(settings.trackPain, false)
        XCTAssertEqual(settings.trackEnergy, true)
        XCTAssertEqual(settings.trackSymptoms, false)
        XCTAssertEqual(settings.trackMeds, true)
        XCTAssertEqual(settings.trackSleep, false)
        XCTAssertEqual(settings.trackHydration, true)
        XCTAssertEqual(settings.trackMeals, false)
        XCTAssertEqual(settings.trackActivities, true)
        XCTAssertEqual(settings.trackWeather, false)
        XCTAssertEqual(settings.trackNotes, true)
        XCTAssertEqual(settings.showFlareToggle, false)
        XCTAssertEqual(settings.trackBowelMovements, true)
        XCTAssertEqual(settings.trackCycle, false)
    }

    func testReplaceAllSummaryMatchesRowCountsAndPlantedRelationships() throws {
        let database = try makeDatabase()
        let summary = try apply(fullScenario(length: 120), to: database)

        let counts = try database.read { db -> (Int, Int, Int) in
            (
                try DailyLog.fetchCount(db),
                try FoodEntry.fetchCount(db),
                try ActivityEntry.fetchCount(db)
            )
        }
        XCTAssertEqual(summary.loggedDays, counts.0)
        XCTAssertEqual(summary.foodEntries, counts.1)
        XCTAssertEqual(summary.activityEntries, counts.2)
        XCTAssertEqual(summary.plantedRelationships.count, DevRelationship.defaults.count)
    }

    func testMedicationHistoryRecordsAddedAndStopped() throws {
        var scenario = fullScenario(length: 120)
        scenario.medications = [DevMedicationSpec(name: "Iron", startDay: 5, stopDay: 40)]
        let database = try makeDatabase()
        try apply(scenario, to: database)

        let history = try database.read { db in try MedicationHistoryEntry.order(Column("id").asc).fetchAll(db) }
        XCTAssertEqual(history.map(\.changeType), ["added", "stopped"])
        let tracked = try database.read { db in try TrackedMedication.fetchAll(db) }
        XCTAssertEqual(tracked.first?.isActive, false)
    }

    func testSimulatedMedicationsBecomeDynamicMetricIdentities() throws {
        let database = try makeDatabase()
        try apply(fullScenario(length: 60), to: database)

        let mealAliases = try database.read { db in
            try MetricIdentityAlias.filter(Column("aliasID").like("meal_%")).fetchAll(db)
        }
        XCTAssertFalse(mealAliases.isEmpty, "Meals should register analytics aliases like the repositories do")
        let foods = try database.read { db in try FoodEntry.fetchAll(db) }
        XCTAssertTrue(foods.allSatisfy { $0.analyticsIdentityID != nil })
    }

    // MARK: - Writer (merge)

    func testMergeKeepsExistingLogAndReusesSymptomByName() throws {
        var scenario = fullScenario(length: 60)
        scenario.writeMode = .mergeKeepExisting
        scenario.symptoms = [DevSymptomSpec(name: "Fatigue", baseline: 0.5)]
        let database = try makeDatabase()

        let existingKey = dayKey(offsetFromStart: 10, scenario: scenario)
        let existingSymptomID = try database.writeReturning { db -> Int64 in
            let symptom = TrackedSymptom(name: "fatigue", displayOrder: 0)
            try symptom.insert(db)
            let symptomID = db.lastInsertedRowID
            let mine = DailyLog(
                date: LocalDayKey.date(from: existingKey, calendar: calendar)!,
                dayKey: existingKey,
                mood: 2,
                notes: "Mine",
                symptomRatings: []
            )
            try mine.insert(db)
            return symptomID
        }

        try apply(scenario, to: database)

        let all = try logs(in: database)
        let kept = try XCTUnwrap(all.first { $0.dayKey == existingKey })
        XCTAssertEqual(kept.mood, 2)
        XCTAssertEqual(kept.notes, "Mine")
        XCTAssertEqual(all.filter { $0.dayKey == existingKey }.count, 1)

        let symptoms = try database.read { db in try TrackedSymptom.fetchAll(db) }
        XCTAssertEqual(symptoms.filter { $0.name.lowercased() == "fatigue" }.count, 1, "Symptom must be reused, not duplicated")
        XCTAssertEqual(symptoms.first?.id, existingSymptomID)
        let generatedRatings = all.filter { $0.dayKey != existingKey }.flatMap(\.symptomRatings)
        XCTAssertFalse(generatedRatings.isEmpty)
        XCTAssertTrue(generatedRatings.allSatisfy { $0.symptomId == existingSymptomID })
    }

    // MARK: - Planted signals (180 days, three seeds)

    private static let signalSeeds: [UInt64] = [0xC10FE, 0xBEEF1, 0x5EED5]

    private func signalLogs(seed: UInt64) throws -> [String: DailyLog] {
        var scenario = DevScenario()
        scenario.seed = seed
        scenario.lengthDays = 180
        let database = try makeDatabase()
        try apply(scenario, to: database)
        return try logsByDayKey(in: database)
    }

    func testSleepHoursPredictNextDayPain() throws {
        for seed in Self.signalSeeds {
            let byDay = try signalLogs(seed: seed)
            var sleep: [Double] = [], nextPain: [Double] = []
            for (key, log) in byDay {
                guard let hours = log.sleep.map({ Double($0.durationMinutes) / 60 }),
                      let next = byDay[dayKey(after: key)], let pain = next.painLevel else { continue }
                sleep.append(hours)
                nextPain.append(Double(pain))
            }
            let correlation = pearson(sleep, nextPain)
            XCTAssertLessThan(correlation, -0.3, "seed \(seed): sleep→next-day pain r = \(correlation)")
        }
    }

    func testHeadacheIsHigherTheDayAfterWine() throws {
        for seed in Self.signalSeeds {
            let byDay = try signalLogs(seed: seed)
            var afterWine: [Double] = [], otherDays: [Double] = []
            for (key, log) in byDay {
                guard let headache = log.symptomRatings.first(where: { $0.symptomName == "Headache" })?.rating else { continue }
                let previousKey = dayKey(before: key)
                if byDay[previousKey]?.meals.contains("Wine") == true {
                    afterWine.append(Double(headache))
                } else {
                    otherDays.append(Double(headache))
                }
            }
            XCTAssertGreaterThan(afterWine.count, 5, "seed \(seed): not enough wine days to test")
            let lift = mean(afterWine) - mean(otherDays)
            XCTAssertGreaterThanOrEqual(lift, 1.5, "seed \(seed): headache lift after wine = \(lift)")
        }
    }

    func testFatigueFallsAfterNaltrexoneOnset() throws {
        for seed in Self.signalSeeds {
            var scenario = DevScenario()
            scenario.seed = seed
            scenario.lengthDays = 180
            let database = try makeDatabase()
            try apply(scenario, to: database)

            let fatigue = try logs(in: database).compactMap { log -> (Int, Double)? in
                guard let fatigueRating = log.symptomRatings.first(where: { $0.symptomName == "Fatigue" })?.rating,
                      let offset = dayOffset(of: log.dayKey, scenario: scenario) else { return nil }
                return (offset, Double(fatigueRating))
            }
            let before = fatigue.filter { $0.0 < 30 }.map(\.1)
            let recent = fatigue.filter { $0.0 >= 150 }.map(\.1)
            XCTAssertLessThan(mean(recent), mean(before), "seed \(seed): fatigue should drop after LDN onset")
        }
    }

    private func dayOffset(of key: String, scenario: DevScenario) -> Int? {
        let start = scenario.dateRange(calendar: calendar, today: today).lowerBound
        guard let date = LocalDayKey.date(from: key, calendar: calendar) else { return nil }
        return calendar.dateComponents([.day], from: start, to: date).day
    }

    private func dayKey(before key: String) -> String {
        let date = LocalDayKey.date(from: key, calendar: calendar)!
        let previous = calendar.date(byAdding: .day, value: -1, to: date)!
        return LocalDayKey.make(for: previous, calendar: calendar)
    }

    // MARK: - Performance

    func testApplyFor730DaysWithEverythingOnStaysUnderThreeSeconds() throws {
        var scenario = fullScenario(length: 730)
        scenario.tracking.bowelMovements = true
        scenario.tracking.cycle = true
        let database = try makeDatabase()

        let start = Date()
        try apply(scenario, to: database)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertLessThan(elapsed, 3.0, "apply took \(elapsed)s")
    }
}
#endif
