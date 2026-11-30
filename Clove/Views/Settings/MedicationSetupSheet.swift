import SwiftUI

enum MedicationDisplayFormatter {
    static func detailLine(dosage: String, instructions: String) -> String {
        let parts = [
            dosage.trimmingCharacters(in: .whitespacesAndNewlines),
            instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        ].filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }
}

enum MedicationReorderHelper {
    static func move(
        _ items: [TrackedMedication],
        from source: IndexSet,
        to destination: Int
    ) -> [TrackedMedication] {
        var copy = items
        copy.move(fromOffsets: source, toOffset: destination)
        return copy
    }

    static func move(
        _ items: [TrackedMedication],
        at index: Int,
        by delta: Int
    ) -> [TrackedMedication]? {
        let target = index + delta
        guard items.indices.contains(index), items.indices.contains(target), target != index else {
            return nil
        }
        var copy = items
        let element = copy.remove(at: index)
        copy.insert(element, at: target)
        return copy
    }

    static func combinedOrderIDs(
        daily: [TrackedMedication],
        asNeeded: [TrackedMedication]
    ) -> [Int64] {
        (daily + asNeeded).compactMap(\.id)
    }
}

struct MedicationSetupSheet: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var activeMedications: [TrackedMedication] = []
    @State private var stoppedMedications: [TrackedMedication] = []
    @State private var recentChangesCount = 0
    @State private var totalHistoryCount = 0
    @State private var stoppedExpanded = false
    @State private var editMode: EditMode = .inactive
    @State private var editorMode: SettingsMedicationEditorMode?
    @State private var medicationPendingStop: TrackedMedication?
    @State private var medicationPendingDeletion: TrackedMedication?
    @State private var statusMessage: String?
    @State private var loadError: String?

    private let medicationRepo: any MedicationRepositoryProtocol
    private let suggestionRepo = SuggestionRepository.shared

    init(medicationRepo: any MedicationRepositoryProtocol = MedicationRepository.shared) {
        self.medicationRepo = medicationRepo
    }

    private var dailyMedications: [TrackedMedication] {
        activeMedications.filter { !$0.isAsNeeded }
    }

    private var asNeededMedications: [TrackedMedication] {
        activeMedications.filter(\.isAsNeeded)
    }

    private var canReorder: Bool {
        dailyMedications.count > 1 || asNeededMedications.count > 1
    }

    private var isReordering: Bool {
        editMode.isEditing
    }

    var body: some View {
        List {
            if !activeMedications.isEmpty {
                overviewSection
            }

            if let loadError {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(loadError, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(CloveColors.error)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Try again") {
                            reloadAll()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.shared.accent)
                        .frame(minHeight: 44)
                    }
                    .listRowBackground(CloveColors.card)
                }
            }

            if let statusMessage {
                Section {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(CloveColors.success)
                            .accessibilityHidden(true)
                        Text(statusMessage)
                            .font(.subheadline)
                            .foregroundStyle(CloveColors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button {
                            setStatusMessage(nil)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CloveColors.secondaryText)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss notice")
                    }
                    .listRowBackground(CloveColors.card)
                    .accessibilityElement(children: .contain)
                }
            }

            if activeMedications.isEmpty && stoppedMedications.isEmpty && loadError == nil {
                emptyStateSection
            } else {
                if activeMedications.isEmpty && !stoppedMedications.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("No active medications")
                                .font(.headline)
                                .foregroundStyle(CloveColors.primaryText)
                            Text("You can add a new medication or resume one from Stopped below.")
                                .font(.subheadline)
                                .foregroundStyle(CloveColors.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            Button {
                                editorMode = .add
                            } label: {
                                Label("Add medication", systemImage: "plus.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.roundedRectangle(radius: 12))
                            .tint(Theme.shared.accent)
                        }
                        .padding(.vertical, 6)
                        .listRowBackground(CloveColors.card)
                    }
                }

                if !dailyMedications.isEmpty {
                    activeMedicationSection(
                        title: "Every day",
                        footer: isReordering
                            ? "Drag handles to reorder how daily medications appear on Today."
                            : "Shown as a daily checklist on Today.",
                        medications: dailyMedications,
                        isAsNeededSection: false
                    )
                }

                if !asNeededMedications.isEmpty {
                    activeMedicationSection(
                        title: "As needed",
                        footer: isReordering
                            ? "Drag handles to reorder how as-needed medications appear on Today."
                            : "Shown separately on Today for days when you take them.",
                        medications: asNeededMedications,
                        isAsNeededSection: true
                    )
                }

                if !stoppedMedications.isEmpty && !isReordering {
                    stoppedSection
                }

                if totalHistoryCount > 0 && !isReordering {
                    historySection
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(CloveColors.background)
        .environment(\.editMode, $editMode)
        .navigationTitle("Manage Medications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if canReorder {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isReordering ? "Done" : "Reorder", systemImage: isReordering ? "checkmark" : "arrow.up.arrow.down") {
                        toggleReordering()
                    }
                    .labelStyle(.titleOnly)
                    .fontWeight(.semibold)
                    .tint(Theme.shared.accent)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isReordering && !activeMedications.isEmpty {
                Button { editorMode = .add } label: {
                    Label("Add medication", systemImage: "plus")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 16))
                .tint(Theme.shared.accent)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
        }
        .onAppear {
            reloadAll()
        }
        .sheet(item: $editorMode) { mode in
            SettingsMedicationEditorSheet(
                mode: mode,
                medicationRepo: medicationRepo,
                suggestionRepo: suggestionRepo
            ) { message in
                reloadAll()
                if let message {
                    announceStatus(message)
                }
            }
        }
        .alert("Stop tracking?", isPresented: stopAlertPresented) {
            Button("Stop tracking") { confirmStop() }
            Button("Cancel", role: .cancel) { medicationPendingStop = nil }
        } message: {
            Text(MedicationTrackingCopy.stopTrackingMessage)
        }
        .alert("Delete permanently?", isPresented: deleteAlertPresented) {
            Button("Delete", role: .destructive) { confirmDelete() }
            Button("Cancel", role: .cancel) { medicationPendingDeletion = nil }
        } message: {
            Text(MedicationTrackingCopy.deleteMessage)
        }
    }

    // MARK: - Sections

    private var overviewSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(isReordering ? "Make it your order" : "Your medications")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(CloveColors.primaryText)
                Text(isReordering
                     ? "Drag the handles to arrange each group. Your order saves automatically and appears on Today."
                     : "Keep your daily routine and as-needed medications together. Tap a medication to make changes.")
                    .font(.subheadline)
                    .foregroundStyle(CloveColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
        }
    }

    private var emptyStateSection: some View {
        Section {
            VStack(spacing: 16) {
                Image(systemName: CloveSymbols.medication)
                    .font(.largeTitle)
                    .foregroundStyle(Theme.shared.accent)
                    .frame(width: 64, height: 64)
                    .background(Theme.shared.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityHidden(true)

                VStack(spacing: 6) {
                    Text("No medications yet")
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .foregroundStyle(CloveColors.primaryText)
                    Text("Add daily prescriptions or as-needed medications. You can pause or change them anytime without losing past logs.")
                        .font(.subheadline)
                        .foregroundStyle(CloveColors.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    editorMode = .add
                } label: {
                    Label("Add medication", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .tint(Theme.shared.accent)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .listRowBackground(CloveColors.card)
        }
    }

    private func activeMedicationSection(
        title: String,
        footer: String,
        medications: [TrackedMedication],
        isAsNeededSection: Bool
    ) -> some View {
        Section {
            ForEach(Array(medications.enumerated()), id: \.element.id) { index, medication in
                activeRow(
                    medication,
                    index: index,
                    count: medications.count,
                    isAsNeededSection: isAsNeededSection
                )
                .listRowBackground(CloveColors.card)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        medicationPendingDeletion = medication
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }

                    Button {
                        medicationPendingStop = medication
                    } label: {
                        Label("Stop", systemImage: "pause.circle")
                    }
                    .tint(.orange)
                }
            }
            .onMove { source, destination in
                if isAsNeededSection {
                    moveAsNeeded(from: source, to: destination)
                } else {
                    moveDaily(from: source, to: destination)
                }
            }
        } header: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CloveColors.primaryText)
                Text("\(medications.count)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(CloveColors.secondaryText)
                Spacer()
            }
            .textCase(nil)
            .padding(.bottom, 4)
        } footer: {
            if !isReordering {
                Text(footer)
            }
        }
    }

    private func activeRow(
        _ medication: TrackedMedication,
        index: Int,
        count: Int,
        isAsNeededSection: Bool
    ) -> some View {
        let detail = MedicationDisplayFormatter.detailLine(
            dosage: medication.dosage,
            instructions: medication.instructions
        )

        return HStack(alignment: .center, spacing: 8) {
            Button {
                guard !isReordering else { return }
                editorMode = .edit(medication)
            } label: {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: medication.isAsNeeded ? "pills.fill" : "pill.fill")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Theme.shared.accent)
                        .frame(width: 44, height: 44)
                        .background(Theme.shared.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(medication.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(CloveColors.primaryText)
                        if !medication.dosage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(medication.dosage)
                                .font(.subheadline)
                                .foregroundStyle(CloveColors.secondaryText)
                        }
                        if !medication.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isReordering {
                            Text(medication.instructions)
                                .font(.footnote)
                                .foregroundStyle(CloveColors.secondaryText)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!isReordering)
            .accessibilityLabel(detail.isEmpty ? medication.name : "\(medication.name), \(detail)")
            .accessibilityHint(isReordering ? "Drag to reorder" : "Double tap to edit medication")

            if !isReordering {
                Menu {
                    Button {
                        editorMode = .edit(medication)
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }

                    Button {
                        toggleSchedule(medication)
                    } label: {
                        Label(
                            medication.isAsNeeded ? "Switch to Every day" : "Switch to As needed",
                            systemImage: medication.isAsNeeded ? "calendar" : "pills"
                        )
                    }

                    if count > 1 {
                        if index > 0 {
                            Button {
                                nudge(at: index, delta: -1, isAsNeededSection: isAsNeededSection)
                            } label: {
                                Label("Move up", systemImage: "arrow.up")
                            }
                        }
                        if index < count - 1 {
                            Button {
                                nudge(at: index, delta: 1, isAsNeededSection: isAsNeededSection)
                            } label: {
                                Label("Move down", systemImage: "arrow.down")
                            }
                        }
                    }

                    Button {
                        medicationPendingStop = medication
                    } label: {
                        Label("Stop tracking", systemImage: "pause.circle")
                    }

                    Divider()

                    Button(role: .destructive) {
                        medicationPendingDeletion = medication
                    } label: {
                        Label("Delete permanently", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(CloveColors.secondaryText)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .accessibilityLabel("Options for \(medication.name)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Move up") {
            guard index > 0 else { return }
            nudge(at: index, delta: -1, isAsNeededSection: isAsNeededSection)
        }
        .accessibilityAction(named: "Move down") {
            guard index < count - 1 else { return }
            nudge(at: index, delta: 1, isAsNeededSection: isAsNeededSection)
        }
    }

    private var stoppedSection: some View {
        Section {
            DisclosureGroup(isExpanded: $stoppedExpanded) {
                ForEach(stoppedMedications, id: \.id) { medication in
                    stoppedRow(medication)
                }
            } label: {
                HStack(spacing: 8) {
                    Text("Stopped")
                        .font(.body.weight(.medium))
                        .foregroundStyle(CloveColors.primaryText)
                    Spacer(minLength: 8)
                    Text("\(stoppedMedications.count)")
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(CloveColors.secondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(CloveColors.secondaryText.opacity(0.14), in: Capsule())
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .listRowBackground(CloveColors.card)
        } footer: {
            Text("Stopped medications stay off Today. Past logs and history remain on this device.")
        }
    }

    private func stoppedRow(_ medication: TrackedMedication) -> some View {
        let subtitle = stoppedSubtitle(for: medication)
        let info = Button {
            editorMode = .edit(medication)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(medication.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(CloveColors.primaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(medication.name), \(subtitle)")
        .accessibilityHint("Double tap to edit or delete")

        let resumeButton = Button("Resume") {
            resume(medication)
        }
        .buttonStyle(.bordered)
        .tint(Theme.shared.accent)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel("Resume \(medication.name)")
        .accessibilityHint("Shows this medication on Today again and keeps its history")

        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                info
                resumeButton
            }
            VStack(alignment: .leading, spacing: 8) {
                info
                resumeButton
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                medicationPendingDeletion = medication
            } label: {
                Label("Delete", systemImage: "trash")
            }

            Button {
                resume(medication)
            } label: {
                Label("Resume", systemImage: "play.circle")
            }
            .tint(Theme.shared.accent)
        }
    }

    private var historySection: some View {
        Section {
            NavigationLink(value: SettingsRoute.medicationHistory) {
                SettingsLinkLabel(
                    icon: "clock.fill",
                    color: .blue,
                    title: "Medication History",
                    detail: historyDetailText
                )
            }
            .listRowBackground(CloveColors.card)
        }
    }

    private var historyDetailText: String {
        switch recentChangesCount {
        case 0: "View changes over time"
        case 1: "1 change in the last 7 days"
        default: "\(recentChangesCount) changes in the last 7 days"
        }
    }

    private func stoppedSubtitle(for medication: TrackedMedication) -> String {
        let trimmedDosage = medication.dosage.trimmingCharacters(in: .whitespacesAndNewlines)
        let schedule = medication.isAsNeeded ? "As needed" : "Every day"
        return trimmedDosage.isEmpty ? schedule : "\(trimmedDosage) · \(schedule)"
    }

    // MARK: - Actions & Persistence

    private func reloadAll() {
        do {
            activeMedications = try medicationRepo.loadTrackedMedications()
            loadError = nil
        } catch {
            loadError = "Your medications couldn't be loaded. Try again in a moment."
        }
        stoppedMedications = medicationRepo.getStoppedMedications()
        if activeMedications.isEmpty && !stoppedMedications.isEmpty {
            stoppedExpanded = true
        }
        if !canReorder && isReordering {
            editMode = .inactive
        }

        let allHistory = medicationRepo.getMedicationHistory(for: nil)
        totalHistoryCount = allHistory.count
        let sevenDaysAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        recentChangesCount = allHistory.filter { $0.changeDate >= sevenDaysAgo }.count
    }

    private func toggleReordering() {
        let next: EditMode = isReordering ? .inactive : .active
        if reduceMotion {
            editMode = next
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                editMode = next
            }
        }
    }

    private func moveDaily(from source: IndexSet, to destination: Int) {
        let updatedDaily = MedicationReorderHelper.move(dailyMedications, from: source, to: destination)
        persistOrder(daily: updatedDaily, asNeeded: asNeededMedications)
    }

    private func moveAsNeeded(from source: IndexSet, to destination: Int) {
        let updatedAsNeeded = MedicationReorderHelper.move(asNeededMedications, from: source, to: destination)
        persistOrder(daily: dailyMedications, asNeeded: updatedAsNeeded)
    }

    private func nudge(at index: Int, delta: Int, isAsNeededSection: Bool) {
        if isAsNeededSection {
            guard let updated = MedicationReorderHelper.move(asNeededMedications, at: index, by: delta) else { return }
            persistOrder(daily: dailyMedications, asNeeded: updated)
        } else {
            guard let updated = MedicationReorderHelper.move(dailyMedications, at: index, by: delta) else { return }
            persistOrder(daily: updated, asNeeded: asNeededMedications)
        }
    }

    private func persistOrder(daily: [TrackedMedication], asNeeded: [TrackedMedication]) {
        let orderedIDs = MedicationReorderHelper.combinedOrderIDs(daily: daily, asNeeded: asNeeded)
        do {
            try medicationRepo.reorderMedications(orderedIDs)
            activeMedications = daily + asNeeded
            loadError = nil
            UISelectionFeedbackGenerator().selectionChanged()
        } catch {
            reloadAll()
            loadError = "The new order couldn't be saved. Try again."
        }
    }

    private func toggleSchedule(_ medication: TrackedMedication) {
        guard let id = medication.id else { return }
        let nextIsAsNeeded = !medication.isAsNeeded
        if medicationRepo.updateMedication(
            id: id,
            name: medication.name,
            dosage: medication.dosage,
            instructions: medication.instructions,
            isAsNeeded: nextIsAsNeeded
        ) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            reloadAll()
            let destination = nextIsAsNeeded ? "As needed" : "Every day"
            announceStatus("Moved \(medication.name) to \(destination).")
        }
    }

    private func confirmStop() {
        guard let medication = medicationPendingStop, let id = medication.id else { return }
        medicationPendingStop = nil
        if medicationRepo.stopTracking(id: id) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            stoppedExpanded = true
            reloadAll()
            announceStatus("Stopped tracking \(medication.name). You can resume it anytime.")
        }
    }

    private func resume(_ medication: TrackedMedication) {
        guard let id = medication.id else { return }
        if medicationRepo.resumeTracking(id: id) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            reloadAll()
            announceStatus("\(medication.name) is active again.")
        }
    }

    private func confirmDelete() {
        guard let medication = medicationPendingDeletion, let id = medication.id else { return }
        medicationPendingDeletion = nil
        if medicationRepo.deleteMedication(id: id) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            reloadAll()
            announceStatus("Deleted \(medication.name). Past daily logs were kept.")
        }
    }

    private func announceStatus(_ message: String) {
        setStatusMessage(message)
        AccessibilityNotification.Announcement(message).post()
    }

    private func setStatusMessage(_ message: String?) {
        if reduceMotion {
            statusMessage = message
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                statusMessage = message
            }
        }
    }

    private var stopAlertPresented: Binding<Bool> {
        Binding(get: { medicationPendingStop != nil }, set: { if !$0 { medicationPendingStop = nil } })
    }

    private var deleteAlertPresented: Binding<Bool> {
        Binding(get: { medicationPendingDeletion != nil }, set: { if !$0 { medicationPendingDeletion = nil } })
    }
}

// MARK: - Settings Add / Edit Medication Sheet

private enum SettingsMedicationEditorMode: Identifiable {
    case add
    case edit(TrackedMedication)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let medication): "edit-\(medication.id ?? -1)"
        }
    }
}

private struct SettingsMedicationEditorSheet: View {
    private enum Field: Hashable {
        case name, dosage, instructions
    }

    let mode: SettingsMedicationEditorMode
    let medicationRepo: any MedicationRepositoryProtocol
    let suggestionRepo: SuggestionRepository
    let onFinish: (String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var name = ""
    @State private var dosage = ""
    @State private var instructions = ""
    @State private var isAsNeeded = false
    @State private var duplicateName: String?
    @State private var resumeCandidate: TrackedMedication?
    @State private var confirmStop = false
    @State private var confirmDelete = false
    @FocusState private var focusedField: Field?

    private var existingMedication: TrackedMedication? {
        if case .edit(let medication) = mode { return medication }
        return nil
    }

    private var isEditing: Bool {
        existingMedication != nil
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameChanged: Bool {
        guard let existing = existingMedication else { return false }
        return !trimmedName.isEmpty && trimmedName != existing.name
    }

    private var matchingSuggestions: [String] {
        guard !isEditing, focusedField == .name, !trimmedName.isEmpty else { return [] }
        let existingNames = Set(medicationRepo.getTrackedMedications().map(\.normalizedName))
        let normalizedQuery = TrackedMedication.normalizedName(trimmedName)
        return suggestionRepo.getFilteredSuggestions(for: .medications, query: trimmedName)
            .filter { suggestion in
                let normalized = TrackedMedication.normalizedName(suggestion)
                return !existingNames.contains(normalized) && normalized != normalizedQuery
            }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .center, spacing: 14) {
                        Image(systemName: "pills.fill")
                            .font(.title2)
                            .foregroundStyle(Theme.shared.accent)
                            .frame(width: 56, height: 56)
                            .background(Theme.shared.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(isEditing ? "Medication details" : "Build your routine")
                                .font(.system(.title3, design: .rounded, weight: .bold))
                                .foregroundStyle(CloveColors.primaryText)
                            Text(isEditing ? "Keep your list up to date." : "A name is all you need to get started.")
                                .font(.subheadline)
                                .foregroundStyle(CloveColors.secondaryText)
                        }
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 8) {
                            SettingsMedicationField(
                                title: "Name",
                                text: $name,
                                prompt: "e.g., Lisinopril or Ibuprofen",
                                submitLabel: .next,
                                onSubmit: { focusedField = .dosage }
                            )
                            .focused($focusedField, equals: .name)

                            if !matchingSuggestions.isEmpty {
                                MedicationSuggestionList(suggestions: matchingSuggestions) { selected in
                                    name = selected
                                    focusedField = .dosage
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                                .padding(.horizontal, 12)
                                .padding(.bottom, 12)
                            }
                        }

                        if nameChanged {
                            Text(MedicationTrackingCopy.renameChartNote)
                                .font(.footnote)
                                .foregroundStyle(CloveColors.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 12)
                        }

                        Divider().padding(.horizontal, 16)
                        SettingsMedicationField(
                            title: "Dosage · optional",
                            text: $dosage,
                            prompt: "e.g., 10 mg",
                            submitLabel: .next,
                            onSubmit: { focusedField = .instructions }
                        )
                        .focused($focusedField, equals: .dosage)

                        Divider().padding(.horizontal, 16)
                        SettingsMedicationField(
                            title: "Instructions · optional",
                            text: $instructions,
                            prompt: "e.g., Take with food",
                            submitLabel: .done,
                            onSubmit: { focusedField = nil }
                        )
                        .focused($focusedField, equals: .instructions)
                    }

                    .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 18))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("When do you take it?")
                            .font(.headline)
                            .foregroundStyle(CloveColors.primaryText)
                        MedicationScheduleOption(
                            title: "Every day",
                            detail: "A daily check on Today",
                            icon: "calendar",
                            isSelected: !isAsNeeded
                        ) { setAsNeeded(false) }
                        MedicationScheduleOption(
                            title: "As needed",
                            detail: "Shown separately for days you take it",
                            icon: "pills",
                            isSelected: isAsNeeded
                        ) { setAsNeeded(true) }
                    }

                    if let existing = existingMedication {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Status")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CloveColors.secondaryText)

                            if existing.isActive {
                                Button {
                                    confirmStop = true
                                } label: {
                                    Label("Stop tracking", systemImage: "pause.circle")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(CloveColors.primaryText)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            } else {
                                Text(MedicationTrackingCopy.stoppedMessage)
                                    .font(.footnote)
                                    .foregroundStyle(CloveColors.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                                Button {
                                    if let id = existing.id, medicationRepo.resumeTracking(id: id) {
                                        onFinish("\(existing.name) is active again.")
                                        dismiss()
                                    }
                                } label: {
                                    Label("Resume tracking", systemImage: "play.circle")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Theme.shared.accent)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }

                            Button(role: .destructive) {
                                confirmDelete = true
                            } label: {
                                Label("Delete permanently", systemImage: "trash")
                                    .font(.body.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }

                            Text(MedicationTrackingCopy.stopVsDeleteCaption)
                                .font(.footnote)
                                .foregroundStyle(CloveColors.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(CloveColors.background.ignoresSafeArea())
            .navigationTitle(isEditing ? "Edit medication" : "Add medication")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(CloveColors.secondaryText)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button(action: save) {
                    Text(isEditing ? "Save changes" : "Add medication")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(trimmedName.isEmpty ? CloveColors.secondaryText : .white)
                        .background(
                            trimmedName.isEmpty ? CloveColors.card : Theme.shared.accent,
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                }
                .buttonStyle(.plain)
                .disabled(trimmedName.isEmpty)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear {
            if let existing = existingMedication {
                name = existing.name
                dosage = existing.dosage
                instructions = existing.instructions
                isAsNeeded = existing.isAsNeeded
            }
        }
        .alert("Resume \(resumeCandidate?.name ?? "this medication")?", isPresented: resumeAlertPresented) {
            Button("Resume") { confirmResume() }
            Button("Cancel", role: .cancel) { resumeCandidate = nil }
        } message: {
            Text("This medication is stopped. Resume it instead of adding another copy.")
        }
        .alert("Already on your list", isPresented: duplicateAlertPresented) {
            Button("OK", role: .cancel) { duplicateName = nil }
        } message: {
            Text("\(duplicateName ?? "This medication") is already on your list.")
        }
        .alert("Stop tracking?", isPresented: $confirmStop) {
            Button("Stop tracking") {
                if let existing = existingMedication, let id = existing.id, medicationRepo.stopTracking(id: id) {
                    onFinish("Stopped tracking \(existing.name). You can resume it anytime.")
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(MedicationTrackingCopy.stopTrackingMessage)
        }
        .alert("Delete permanently?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if let existing = existingMedication, let id = existing.id, medicationRepo.deleteMedication(id: id) {
                    onFinish("Deleted \(existing.name). Past daily logs were kept.")
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(MedicationTrackingCopy.deleteMessage)
        }
    }

    private func setAsNeeded(_ value: Bool) {
        if reduceMotion {
            isAsNeeded = value
        } else {
            withAnimation(.easeInOut(duration: 0.16)) {
                isAsNeeded = value
            }
        }
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        let trimmedDosage = dosage.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInstructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)

        if let existing = existingMedication, let id = existing.id {
            let activeDuplicate = medicationRepo.getTrackedMedications().contains {
                $0.id != id && $0.hasSameName(as: trimmedName)
            }
            let stoppedDuplicate = medicationRepo.getStoppedMedications().contains {
                $0.id != id && $0.hasSameName(as: trimmedName)
            }
            if activeDuplicate || stoppedDuplicate {
                duplicateName = trimmedName
                return
            }
            if medicationRepo.updateMedication(
                id: id,
                name: trimmedName,
                dosage: trimmedDosage,
                instructions: trimmedInstructions,
                isAsNeeded: isAsNeeded
            ) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onFinish("Updated \(trimmedName).")
                dismiss()
            }
            return
        }

        if let existingActive = medicationRepo.getTrackedMedications().first(where: { $0.hasSameName(as: trimmedName) }) {
            duplicateName = existingActive.name
            return
        }
        if let existingStopped = medicationRepo.getStoppedMedications().first(where: { $0.hasSameName(as: trimmedName) }) {
            resumeCandidate = existingStopped
            return
        }

        let medication = TrackedMedication(
            name: trimmedName,
            dosage: trimmedDosage,
            instructions: trimmedInstructions,
            isAsNeeded: isAsNeeded
        )
        if medicationRepo.saveMedicationWithHistory(medication, changeType: "added", oldValue: nil, newValue: trimmedName) {
            suggestionRepo.addSuggestion(trimmedName, for: .medications)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onFinish("Added \(trimmedName).")
            dismiss()
        }
    }

    private func confirmResume() {
        guard let candidate = resumeCandidate, let id = candidate.id else { return }
        resumeCandidate = nil
        guard medicationRepo.resumeTracking(id: id) else { return }

        let trimmedDosage = dosage.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInstructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalDosage = trimmedDosage.isEmpty ? candidate.dosage : trimmedDosage
        let finalInstructions = trimmedInstructions.isEmpty ? candidate.instructions : trimmedInstructions
        if finalDosage != candidate.dosage
            || finalInstructions != candidate.instructions
            || isAsNeeded != candidate.isAsNeeded {
            _ = medicationRepo.updateMedication(
                id: id,
                name: candidate.name,
                dosage: finalDosage,
                instructions: finalInstructions,
                isAsNeeded: isAsNeeded
            )
        }
        suggestionRepo.addSuggestion(candidate.name, for: .medications)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onFinish("\(candidate.name) is active again.")
        dismiss()
    }

    private var resumeAlertPresented: Binding<Bool> {
        Binding(get: { resumeCandidate != nil }, set: { if !$0 { resumeCandidate = nil } })
    }

    private var duplicateAlertPresented: Binding<Bool> {
        Binding(get: { duplicateName != nil }, set: { if !$0 { duplicateName = nil } })
    }
}


private struct SettingsMedicationField: View {
    let title: String
    @Binding var text: String
    let prompt: String
    let submitLabel: SubmitLabel
    let onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(CloveColors.secondaryText)
            TextField(prompt, text: $text)
                .font(.body)
                .foregroundStyle(CloveColors.primaryText)
                .lineLimit(1...4)
                .submitLabel(submitLabel)
                .onSubmit(onSubmit)
                .accessibilityLabel(title)
        }
        .padding(16)
    }
}

#Preview {
    NavigationStack {
        MedicationSetupSheet()
    }
}
