#if DEBUG
import Foundation

// STUB — implemented by the "Scenario engine" work stream. The public signatures below are
// the contract the Data Lab UI and presets build against; keep them stable.

/// One simulated day, for the Data Lab live preview sparkline.
struct DevPreviewDay: Identifiable, Equatable {
    var id: String { dayKey }
    let date: Date
    let dayKey: String
    /// False on days the simulated person skipped logging (values are still filled so the
    /// sparkline shows the underlying shape).
    let logged: Bool
    let isFlare: Bool
    /// 0–10 scales, nil when that tracker is off.
    let mood: Double?
    let pain: Double?
    let energy: Double?
}

/// What a write produced, for the result banner and the Data Lab summary.
struct DevGenerationSummary: Equatable {
    var loggedDays = 0
    var symptoms = 0
    var medications = 0
    var foodEntries = 0
    var activityEntries = 0
    var bowelMovements = 0
    var cycleDays = 0
    var plantedRelationships: [String] = []

    var bannerText: String {
        "Generated \(loggedDays) days · \(symptoms) symptoms · \(medications) meds · \(foodEntries) meals · \(activityEntries) activities"
    }
}

enum ScenarioEngine {
    /// Fast, pure simulation of the scenario's daily mood/pain/energy for previews.
    /// Must return exactly `scenario.lengthDays` days in ascending date order, and must
    /// match what `apply` would write for the same scenario.
    static func preview(_ scenario: DevScenario, calendar: Calendar = .current, today: Date = Date()) -> [DevPreviewDay] {
        []
    }

    /// Generates the scenario and writes it to the database according to `scenario.writeMode`.
    /// Also updates `UserSettings` tracking toggles to match `scenario.tracking` and bumps the
    /// analytics revision so Insights recomputes.
    @discardableResult
    static func apply(
        _ scenario: DevScenario,
        to databaseManager: DatabaseManaging = DatabaseManager.shared,
        calendar: Calendar = .current,
        today: Date = Date()
    ) throws -> DevGenerationSummary {
        DevGenerationSummary()
    }
}
#endif
