#if DEBUG
import SwiftUI
import UIKit

/// Every daily log, newest day first, with the fields that matter at a glance.
struct DevDailyLogsView: View {
    var queries: DevInspectorQueries = .production

    @State private var logs: [DailyLog] = []
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError {
                Text(loadError).font(.footnote).foregroundStyle(CloveColors.error)
            } else if logs.isEmpty {
                Text("No daily logs yet.").foregroundStyle(CloveColors.secondaryText)
            }
            ForEach(logs) { log in
                NavigationLink {
                    DevDailyLogDetailView(log: log)
                } label: {
                    DevDailyLogRow(log: log)
                }
                .listRowBackground(DevStyle.cardBackground)
            }
        }
        .scrollContentBackground(.hidden)
        .background(DevStyle.screenBackground.ignoresSafeArea())
        .navigationTitle("Daily logs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Text("\(logs.count) days")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(CloveColors.secondaryText)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        do {
            logs = try queries.dailyLogs()
            loadError = nil
        } catch {
            loadError = "Couldn't read daily logs: \(error.localizedDescription)"
        }
    }
}

private struct DevDailyLogRow: View {
    let log: DailyLog

    private var adherenceText: String? {
        let entries = log.medicationAdherence
        guard !entries.isEmpty else { return nil }
        return "\(entries.filter(\.wasTaken).count)/\(entries.count) meds"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(log.dayKey)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(CloveColors.primaryText)
                HStack(spacing: 6) {
                    if let mood = log.mood { DevMetricPill(label: "M", value: mood, tint: .blue) }
                    if let pain = log.painLevel { DevMetricPill(label: "P", value: pain, tint: .red) }
                    if let energy = log.energyLevel { DevMetricPill(label: "E", value: energy, tint: .yellow) }
                    if log.isFlareDay {
                        Label("Flare", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.pink.gradient, in: Capsule())
                    }
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(log.symptomRatings.count) symptoms")
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
                if let adherenceText {
                    Text(adherenceText)
                        .font(.caption)
                        .foregroundStyle(CloveColors.secondaryText)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct DevMetricPill: View {
    let label: String
    let value: Int
    let tint: Color

    var body: some View {
        Text("\(label) \(value)")
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: Capsule())
    }
}

// MARK: - Detail

/// Every field of one day, decoded where the raw column is JSON.
struct DevDailyLogDetailView: View {
    let log: DailyLog

    var body: some View {
        DevScreen(log.dayKey) {
            DevGroup("Ratings") {
                DevValueRow(icon: "face.smiling", tint: .blue, title: "Mood", value: display(log.mood))
                DevValueRow(icon: "bandage", tint: .red, title: "Pain", value: display(log.painLevel))
                DevValueRow(icon: "bolt.fill", tint: .yellow, title: "Energy", value: display(log.energyLevel))
                DevValueRow(icon: "drop.fill", tint: .cyan, title: "Water", value: log.waterIntake.map { "\($0) oz" } ?? "—")
                DevValueRow(icon: "flag.fill", tint: .pink, title: "Flare day", value: log.isFlareDay ? "Yes" : "No")
            }

            DevGroup("Sleep") {
                if let sleep = log.sleep {
                    DevValueRow(icon: "bed.double.fill", tint: .indigo, title: "Bedtime", value: sleep.bedtime.formatted(date: .abbreviated, time: .shortened))
                    DevValueRow(icon: "sunrise.fill", tint: .orange, title: "Wake time", value: sleep.wakeTime.formatted(date: .abbreviated, time: .shortened))
                    DevValueRow(icon: "timer", tint: .purple, title: "Duration", value: sleep.durationText)
                    DevValueRow(icon: "globe", tint: .gray, title: "Time zone", value: sleep.timeZoneIdentifier)
                } else {
                    DevValueRow(icon: "bed.double", tint: .indigo, title: "Sleep", value: "Not logged")
                }
            }

            DevGroup("Symptoms", footer: log.symptomRatings.isEmpty ? nil : "Stored as JSON in symptomRatingsJSON.") {
                if log.symptomRatings.isEmpty {
                    DevValueRow(icon: "stethoscope", tint: .orange, title: "Symptoms", value: "None")
                } else {
                    ForEach(log.symptomRatings, id: \.symptomId) { rating in
                        DevValueRow(
                            icon: rating.isBinary ? "checkmark.circle" : "gauge.medium",
                            tint: .orange,
                            title: rating.symptomName,
                            value: rating.isBinary ? "Yes" : "\(rating.rating)"
                        )
                    }
                }
            }

            DevGroup("Medications", footer: log.medicationAdherence.isEmpty ? nil : "Adherence is stored as JSON in medicationAdherenceJSON.") {
                if log.medicationAdherence.isEmpty {
                    DevValueRow(icon: "pills", tint: .purple, title: "Adherence", value: "None")
                } else {
                    ForEach(Array(log.medicationAdherence.enumerated()), id: \.offset) { _, entry in
                        DevValueRow(
                            icon: entry.wasTaken ? "checkmark.circle.fill" : "xmark.circle",
                            tint: entry.wasTaken ? .green : .gray,
                            title: entry.medicationName,
                            value: adherenceSummary(entry)
                        )
                    }
                }
                if !log.medicationsTaken.isEmpty {
                    DevValueRow(icon: "list.bullet", tint: .purple, title: "Taken (names)", value: log.medicationsTaken.joined(separator: ", "))
                }
            }

            DevGroup("Meals & activities") {
                DevValueRow(icon: "fork.knife", tint: .green, title: "Meals", value: listText(log.meals))
                DevValueRow(icon: "figure.run", tint: .cyan, title: "Activities", value: listText(log.activities))
            }

            DevGroup("Notes & weather") {
                DevValueRow(icon: "cloud.sun", tint: .mint, title: "Weather", value: log.weather ?? "—")
                if let notes = log.notes, !notes.isEmpty {
                    DevCard {
                        Text("Notes").font(.subheadline.weight(.semibold)).foregroundStyle(CloveColors.secondaryText)
                        Text(notes).font(.body).foregroundStyle(CloveColors.primaryText).textSelection(.enabled)
                    }
                } else {
                    DevValueRow(icon: "note.text", tint: .indigo, title: "Notes", value: "—")
                }
            }

            DevGroup("Record") {
                DevValueRow(icon: "number", tint: .gray, title: "Row id", value: log.id.map { "\($0)" } ?? "—")
                DevValueRow(icon: "clock", tint: .gray, title: "Date stored", value: log.date.formatted(date: .abbreviated, time: .standard))
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = Self.json(for: log)
                    DevMenu.shared.notify("Copied JSON for \(log.dayKey)", style: .info)
                } label: {
                    Label("Copy JSON", systemImage: "curlybraces")
                }
                .accessibilityLabel("Copy JSON")
            }
        }
    }

    // MARK: Formatting

    private func display(_ value: Int?) -> String {
        value.map { "\($0)" } ?? "—"
    }

    private func listText(_ values: [String]) -> String {
        values.isEmpty ? "—" : values.joined(separator: ", ")
    }

    private func adherenceSummary(_ entry: MedicationAdherence) -> String {
        var parts = [entry.wasTaken ? "taken" : "not taken"]
        if entry.isAsNeeded { parts.append("as needed") }
        if let dosage = entry.dosage, !dosage.isEmpty { parts.append(dosage) }
        if entry.isJustToday { parts.append("just today") }
        if let notes = entry.notes, !notes.isEmpty { parts.append("“\(notes)”") }
        return parts.joined(separator: " · ")
    }

    /// The stored row as JSON, with ISO 8601 dates. Sorted keys keep copies comparable.
    static func json(for log: DailyLog) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(log), let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
#endif
