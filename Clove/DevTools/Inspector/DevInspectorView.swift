#if DEBUG
import SwiftUI
import UIKit

/// "Inspector": what is in the database, the raw rows, UserDefaults, snapshots, and migrations.
struct DevInspectorView: View {
    @State private var summary = DevInspectorSummary.empty

    var body: some View {
        DevScreen("Inspector") {
            overviewCard
            databaseCard

            DevGroup("Browse") {
                DevLinkRow(icon: "tablecells", tint: .indigo, title: "Tables", subtitle: "Every table, with row counts") {
                    DevTablesView()
                }
                DevLinkRow(icon: "calendar", tint: .blue, title: "Daily logs", subtitle: "\(summary.overview.loggedDays) days, newest first") {
                    DevDailyLogsView()
                }
                DevLinkRow(icon: "gearshape.2", tint: .gray, title: "UserDefaults", subtitle: "\(summary.defaultsCount) keys in the app domain") {
                    DevDefaultsView()
                }
                DevLinkRow(icon: "externaldrive.fill", tint: .orange, title: "Snapshots", subtitle: "\(summary.snapshotCount) saved for restoring") {
                    DevSnapshotsView()
                }
                DevLinkRow(icon: "arrow.triangle.swap", tint: .teal, title: "Migrations", subtitle: "\(summary.migrationCount) applied") {
                    DevMigrationsView()
                }
            }
        }
        .onAppear(perform: reload)
    }

    // MARK: Overview

    private var overviewCard: some View {
        let overview = summary.overview
        let range = DevDataStatus(
            loggedDays: overview.loggedDays,
            firstDayKey: overview.firstDayKey,
            lastDayKey: overview.lastDayKey,
            activeSymptoms: overview.activeSymptoms,
            activeMedications: overview.activeMedications
        ).rangeLabel

        return DevCard {
            Label("Overview", systemImage: "cylinder.split.1x2")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CloveColors.secondaryText)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 14) {
                DevStatTile(value: "\(overview.loggedDays)", label: "Logged days")
                DevStatTile(value: range, label: "Date range")
                DevStatTile(value: ByteCountFormatter.string(fromByteCount: summary.databaseBytes, countStyle: .file), label: "DB file size")
                DevStatTile(value: "\(overview.activeSymptoms)", label: "Symptoms")
                DevStatTile(value: "\(overview.activeMedications)", label: "Medications")
            }
        }
    }

    private var databaseCard: some View {
        let url = DevInspectorQueries.databaseFileURL
        return DevCard {
            Text("DATABASE PATH")
                .font(.caption.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(CloveColors.secondaryText)
            Button {
                UIPasteboard.general.string = url.path
                DevMenu.shared.notify("Database path copied", style: .info)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Text(url.path)
                        .font(.caption.monospaced())
                        .foregroundStyle(CloveColors.primaryText)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Image(systemName: "doc.on.doc")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(DevStyle.accent)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Copies the path")

            ShareLink(item: url) {
                Label("Share database file", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(DevStyle.accent)
        }
    }

    // MARK: Data

    private func reload() {
        let queries = DevInspectorQueries.production
        var next = DevInspectorSummary.empty
        next.overview = (try? queries.overview()) ?? next.overview
        next.tableCount = (try? queries.tables().count) ?? 0
        next.migrationCount = (try? queries.appliedMigrations().count) ?? 0
        next.databaseBytes = DevInspectorQueries.databaseFootprint()
        next.defaultsCount = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?.count ?? 0
        next.snapshotCount = (try? DevSnapshotStore.list(in: DevSnapshotStore.directory()).count) ?? 0
        summary = next
    }
}

private struct DevInspectorSummary {
    var overview: DevInspectorOverview
    var tableCount = 0
    var migrationCount = 0
    var defaultsCount = 0
    var snapshotCount = 0
    var databaseBytes: Int64 = 0

    static let empty = DevInspectorSummary(
        overview: DevInspectorOverview(loggedDays: 0, firstDayKey: nil, lastDayKey: nil, activeSymptoms: 0, activeMedications: 0)
    )
}

// MARK: - Tables

/// One row per table, with its row count on the trailing edge.
struct DevTablesView: View {
    @State private var tables: [DevTableSummary] = []
    @State private var loadError: String?

    var body: some View {
        DevScreen("Tables") {
            DevGroup(
                "Tables",
                footer: loadError ?? "Tap a table to browse its newest \(DevInspectorQueries.rowLimit) rows."
            ) {
                ForEach(tables) { table in
                    NavigationLink {
                        DevTableBrowserView(table: table.name)
                    } label: {
                        DevRowLabel(icon: "tablecells", tint: .indigo, title: table.name) {
                            Text("\(table.rowCount)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(CloveColors.secondaryText)
                        }
                    }
                    .buttonStyle(DevRowButtonStyle())
                }
            }
        }
        .onAppear {
            do {
                tables = try DevInspectorQueries.production.tables()
                loadError = nil
            } catch {
                loadError = "Couldn't read tables: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Migrations

struct DevMigrationsView: View {
    @State private var migrations: [String] = []
    @State private var loadError: String?

    var body: some View {
        DevScreen("Migrations") {
            DevGroup(
                "Applied, in order",
                footer: loadError ?? "\(migrations.count) migrations recorded in grdb_migrations."
            ) {
                ForEach(Array(migrations.enumerated()), id: \.offset) { index, identifier in
                    DevRowLabel(icon: "checkmark.seal", tint: .teal, title: identifier, subtitle: "#\(index + 1)") {
                        EmptyView()
                    }
                }
            }
        }
        .onAppear {
            do {
                migrations = try DevInspectorQueries.production.appliedMigrations()
                loadError = nil
            } catch {
                loadError = "Couldn't read migrations: \(error.localizedDescription)"
            }
        }
    }
}

extension DevInspectorQueries {
    /// Queries against the app's live database.
    static var production: DevInspectorQueries {
        DevInspectorQueries(database: DatabaseManager.shared)
    }
}
#endif
