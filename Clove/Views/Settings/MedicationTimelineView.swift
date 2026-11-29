import SwiftUI

struct MedicationTimelineDayGroup: Identifiable, Equatable {
    let dayStart: Date
    let entries: [MedicationHistoryEntry]

    var id: Date { dayStart }

    static func == (lhs: MedicationTimelineDayGroup, rhs: MedicationTimelineDayGroup) -> Bool {
        lhs.dayStart == rhs.dayStart
            && lhs.entries.map(\.id) == rhs.entries.map(\.id)
            && lhs.entries.map(\.changeType) == rhs.entries.map(\.changeType)
            && lhs.entries.map(\.medicationName) == rhs.entries.map(\.medicationName)
    }
}

struct MedicationTimelineEntryDisplay: Equatable {
    let title: String
    let badge: String
    let icon: String
    let detail: String?
}

enum MedicationTimelinePresentation {
    static func filter(
        _ entries: [MedicationHistoryEntry],
        query: String
    ) -> [MedicationHistoryEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        return entries.filter { entry in
            entry.medicationName.localizedCaseInsensitiveContains(trimmed)
                || display(for: entry).title.localizedCaseInsensitiveContains(trimmed)
                || (entry.oldValue?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (entry.newValue?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    static func groupByDay(
        _ entries: [MedicationHistoryEntry],
        calendar: Calendar = .current
    ) -> [MedicationTimelineDayGroup] {
        let grouped = Dictionary(grouping: entries) { entry in
            calendar.startOfDay(for: entry.changeDate)
        }
        return grouped.keys
            .sorted(by: >)
            .map { day in
                let sortedEntries = (grouped[day] ?? []).sorted { $0.changeDate > $1.changeDate }
                return MedicationTimelineDayGroup(dayStart: day, entries: sortedEntries)
            }
    }

    static func display(for entry: MedicationHistoryEntry) -> MedicationTimelineEntryDisplay {
        let transitionDetail: String? = {
            guard let oldValue = entry.oldValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let newValue = entry.newValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !oldValue.isEmpty,
                  !newValue.isEmpty,
                  oldValue != newValue else {
                return nil
            }
            return "\(oldValue) → \(newValue)"
        }()

        switch entry.changeType {
        case "added":
            return MedicationTimelineEntryDisplay(
                title: "Added \(entry.medicationName)",
                badge: "Added",
                icon: "plus.circle.fill",
                detail: nil
            )
        case "removed":
            return MedicationTimelineEntryDisplay(
                title: "Removed \(entry.medicationName)",
                badge: "Removed",
                icon: "minus.circle.fill",
                detail: nil
            )
        case "stopped":
            return MedicationTimelineEntryDisplay(
                title: "Stopped tracking \(entry.medicationName)",
                badge: "Stopped",
                icon: "pause.circle.fill",
                detail: nil
            )
        case "resumed":
            return MedicationTimelineEntryDisplay(
                title: "Resumed \(entry.medicationName)",
                badge: "Resumed",
                icon: "play.circle.fill",
                detail: nil
            )
        case "dosage_changed":
            return MedicationTimelineEntryDisplay(
                title: "Changed \(entry.medicationName) dosage",
                badge: "Dosage",
                icon: "number.circle.fill",
                detail: transitionDetail
            )
        case "name_changed":
            return MedicationTimelineEntryDisplay(
                title: "Renamed to \(entry.medicationName)",
                badge: "Renamed",
                icon: "textformat.abc",
                detail: transitionDetail
            )
        case "instructions_changed":
            return MedicationTimelineEntryDisplay(
                title: "Updated \(entry.medicationName) instructions",
                badge: "Instructions",
                icon: "doc.text.fill",
                detail: transitionDetail
            )
        case "schedule_changed":
            return MedicationTimelineEntryDisplay(
                title: "Changed \(entry.medicationName) schedule",
                badge: "Schedule",
                icon: "calendar",
                detail: transitionDetail
            )
        default:
            return MedicationTimelineEntryDisplay(
                title: "Updated \(entry.medicationName)",
                badge: "Updated",
                icon: "pencil.circle.fill",
                detail: transitionDetail
            )
        }
    }
}

struct MedicationTimelineView: View {
    @State private var medicationHistory: [MedicationHistoryEntry] = []
    @State private var searchText: String = ""

    private let medicationRepo: any MedicationRepositoryProtocol

    init(medicationRepo: any MedicationRepositoryProtocol = MedicationRepository.shared) {
        self.medicationRepo = medicationRepo
    }

    private var filteredEntries: [MedicationHistoryEntry] {
        MedicationTimelinePresentation.filter(medicationHistory, query: searchText)
    }

    private var dayGroups: [MedicationTimelineDayGroup] {
        MedicationTimelinePresentation.groupByDay(filteredEntries)
    }

    var body: some View {
        Group {
            if dayGroups.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(dayGroups) { group in
                        Section {
                            ForEach(Array(group.entries.enumerated()), id: \.offset) { _, entry in
                                TimelineHistoryRow(entry: entry)
                                    .listRowBackground(CloveColors.card)
                            }
                        } header: {
                            Text(group.dayStart.formatted(date: .abbreviated, time: .omitted))
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CloveColors.background)
        .navigationTitle("Medication History")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search medications"
        )
        .onAppear {
            loadMedicationHistory()
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView {
                Label("No Medication History", systemImage: "clock.arrow.circlepath")
            } description: {
                Text("Additions, dosage updates, schedule changes, and pauses appear here automatically.")
            }
        } else {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private func loadMedicationHistory() {
        medicationHistory = medicationRepo.getMedicationHistory(for: nil)
    }
}

private struct TimelineHistoryRow: View {
    let entry: MedicationHistoryEntry
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var display: MedicationTimelineEntryDisplay {
        MedicationTimelinePresentation.display(for: entry)
    }

    private var tint: Color {
        switch entry.changeType {
        case "added", "resumed": CloveColors.success
        case "removed": CloveColors.error
        case "stopped": .orange
        case "dosage_changed": Theme.shared.accent
        case "name_changed": CloveColors.primary
        case "instructions_changed": .blue
        case "schedule_changed": .purple
        default: CloveColors.secondaryText
        }
    }

    private var formattedTime: String {
        entry.changeDate.formatted(date: .omitted, time: .shortened)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: display.icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(display.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(CloveColors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        badgeView
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(display.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(CloveColors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        badgeView
                    }
                }

                if let detail = display.detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(formattedTime)
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var badgeView: some View {
        Text(display.badge)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
    }

    private var accessibilitySummary: String {
        var parts = [display.title]
        if let detail = display.detail {
            parts.append(detail.replacingOccurrences(of: "→", with: "to"))
        }
        parts.append(formattedTime)
        return parts.joined(separator: ", ")
    }
}

#Preview {
    NavigationStack {
        MedicationTimelineView()
    }
}
