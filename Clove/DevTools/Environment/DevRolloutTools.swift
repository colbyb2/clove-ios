#if DEBUG
import GRDB
import SwiftUI

/// Shows the analytics migration state and offers to preview the recovery screen.
struct DevRolloutSection: View {
    @State private var rollout = AnalyticsRolloutCoordinator.shared

    var body: some View {
        DevGroup(
            "Analytics rollout",
            footer: "Simulating a failure runs the real failure path against a stub database, so no records are touched. Close this menu to see the recovery screen. Retry runs the real database setup."
        ) {
            DevValueRow(icon: "circle.dashed", tint: .gray, title: "State", value: rollout.state.rawValue)
            DevValueRow(icon: "number", tint: .blue, title: "Attempts", value: "\(rollout.attemptCount)")
            DevValueRow(icon: "arrow.up.circle", tint: .teal, title: "Upgraded from an earlier install", value: rollout.isUpgrade ? "Yes" : "No")
            DevValueRow(icon: "exclamationmark.octagon", tint: .red, title: "Error code", value: rollout.errorCode?.rawValue ?? "None")
            if rollout.state != .failed {
                DevActionRow(
                    icon: "xmark.octagon.fill",
                    tint: .red,
                    title: "Simulate migration failure",
                    subtitle: "Shows the recovery screen",
                    confirm: "Mark the database update as failed? Nothing is deleted, and Retry Update restores normal use."
                ) {
                    simulateFailure()
                }
            }
            DevActionRow(
                icon: "arrow.clockwise",
                tint: .green,
                title: "Retry update",
                subtitle: "Runs the real database setup again"
            ) {
                retryUpdate()
            }
        }
    }

    private func simulateFailure() {
        rollout.prepareDatabase(DevFailingDatabase())
        DevMenu.shared.notify("Update marked as failed. Close the menu to see the recovery screen.", style: .info)
    }

    private func retryUpdate() {
        let rollout = rollout
        DevMenu.shared.run("Retrying update…") {
            guard rollout.prepareDatabase(DatabaseManager.shared) else {
                throw DevRolloutError.stillFailing
            }
            return "Update finished"
        }
    }
}

enum DevRolloutError: LocalizedError {
    case forcedFailure
    case stillFailing

    var errorDescription: String? {
        switch self {
        case .forcedFailure: "Simulated migration failure"
        case .stillFailing: "the database setup failed again"
        }
    }
}

/// Stands in for the real database so `AnalyticsRolloutCoordinator.prepareDatabase` takes
/// its failure branch. Every operation throws before it reaches SQLite.
struct DevFailingDatabase: DatabaseManaging {
    func setupDatabase() throws { throw DevRolloutError.forcedFailure }
    func resetDatabase() throws { throw DevRolloutError.forcedFailure }
    func read<T>(_ block: (Database) throws -> T) throws -> T { throw DevRolloutError.forcedFailure }
    func write(_ block: (Database) throws -> Void) throws { throw DevRolloutError.forcedFailure }
    func writeReturning<T>(_ block: (Database) throws -> T) throws -> T { throw DevRolloutError.forcedFailure }
}
#endif
