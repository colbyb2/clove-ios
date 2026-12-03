#if DEBUG
import Foundation
import GRDB

/// Lightweight summary of what's in the database, shown on the dev menu home screen.
struct DevDataStatus: Equatable {
    var loggedDays: Int
    var firstDayKey: String?
    var lastDayKey: String?
    var activeSymptoms: Int
    var activeMedications: Int

    static let empty = DevDataStatus(loggedDays: 0, firstDayKey: nil, lastDayKey: nil, activeSymptoms: 0, activeMedications: 0)

    /// e.g. "6.0 mo", "23 d", or "—" when there are no logs.
    var rangeLabel: String {
        guard let first = firstDayKey.flatMap({ LocalDayKey.date(from: $0, calendar: .current) }),
              let last = lastDayKey.flatMap({ LocalDayKey.date(from: $0, calendar: .current) }) else { return "—" }
        let days = (Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0) + 1
        if days < 60 { return "\(days) d" }
        return String(format: "%.1f mo", Double(days) / 30.44)
    }

    static func load(from databaseManager: DatabaseManaging = DatabaseManager.shared) -> DevDataStatus {
        (try? databaseManager.read { db in
            DevDataStatus(
                loggedDays: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM dailyLog") ?? 0,
                firstDayKey: try String.fetchOne(db, sql: "SELECT MIN(dayKey) FROM dailyLog"),
                lastDayKey: try String.fetchOne(db, sql: "SELECT MAX(dayKey) FROM dailyLog"),
                activeSymptoms: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM trackedSymptom WHERE isActive = 1") ?? 0,
                activeMedications: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM trackedMedication WHERE isActive = 1") ?? 0
            )
        }) ?? .empty
    }
}
#endif
