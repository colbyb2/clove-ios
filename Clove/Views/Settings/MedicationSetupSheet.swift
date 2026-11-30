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
    @Environment(\.settingsHighlight) private var settingsHighlight
    @State private var activeMedications: [TrackedMedication] = []
    @State private var stoppedMedications: [TrackedMedication] = []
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

    private var dailyMedications: [TrackedMedication] { activeMedications.filter { !$0.isAsNeeded } }
    private var asNeededMedications: [TrackedMedication] { activeMedications.filter(\.isAsNeeded) }
    private var canReorder: Bool { dailyMedications.count > 1 || asNeededMedications.count > 1 }
    private var isReordering: Bool { editMode.isEditing }

    var body: some View {
        List {
            if let loadError {
                Section {
                    Label(loadError, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(CloveColors.error)
                    Button("Try again", action: reloadAll)
                }
                .listRowBackground(CloveColors.card)
            }
            if let statusMessage, !isReordering {
                Section {
                    HStack(spacing: 10) {
                        Text(statusMessage).font(.subheadline)
                        Spacer(minLength: 0)
                        Button { setStatusMessage(nil) } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.semibold))
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss notice")
                    }
                    .foregroundStyle(CloveColors.secondaryText)
                }
                .listRowBackground(Color.clear)
                .transition(.opacity)
            }

            if activeMedications.isEmpty && loadError == nil {
                Section {
                    ContentUnavailableView {
                        Label("Your medication list", systemImage: "pills")
                    } description: {
                        Text("Add medications you take daily or as needed.")
                    } actions: {
                        Button("Add medication", systemImage: "plus") { editorMode = .add }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .listRowBackground(Color.clear)
            }

            if !dailyMedications.isEmpty {
                activeSection("Daily", medications: dailyMedications, asNeeded: false)
            }
            if !asNeededMedications.isEmpty {
                activeSection("As needed", medications: asNeededMedications, asNeeded: true)
            }
            if !isReordering {
                if !stoppedMedications.isEmpty { stoppedSection }
                Section {
                    NavigationLink(value: SettingsRoute.medicationHistory) {
                        Label("Medication history", systemImage: "clock.arrow.circlepath")
                            .foregroundStyle(CloveColors.primaryText)
                    }
                }
                .listRowBackground(CloveColors.card)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 8, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(CloveColors.background)
        .environment(\.editMode, $editMode)
        .navigationTitle("Medications")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.shared.accent)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if canReorder {
                    Button(isReordering ? "Done" : "Reorder", action: toggleReordering)
                        .fontWeight(isReordering ? .semibold : .regular)
                }
                if !isReordering {
                    Button("Add medication", systemImage: "plus") { editorMode = .add }
                }
            }
        }
        .onAppear {
            reloadAll()
            revealStoppedIfNeeded()
        }
        .onChange(of: settingsHighlight?.token) { _, _ in revealStoppedIfNeeded() }
        .sheet(item: $editorMode) { mode in
            SettingsMedicationEditorSheet(mode: mode, medicationRepo: medicationRepo, suggestionRepo: suggestionRepo) { message in
                if reduceMotion {
                    reloadAll()
                } else {
                    withAnimation(.snappy(duration: 0.25)) { reloadAll() }
                }
                if let message { announceStatus(message) }
            }
        }
        .alert("Stop tracking?", isPresented: stopAlertPresented) {
            Button("Stop tracking") { confirmStop() }
            Button("Cancel", role: .cancel) { medicationPendingStop = nil }
        } message: { Text(MedicationTrackingCopy.stopTrackingMessage) }
        .alert("Delete permanently?", isPresented: deleteAlertPresented) {
            Button("Delete", role: .destructive) { confirmDelete() }
            Button("Cancel", role: .cancel) { medicationPendingDeletion = nil }
        } message: { Text(MedicationTrackingCopy.deleteMessage) }
    }

    private func activeSection(_ title: String, medications: [TrackedMedication], asNeeded: Bool) -> some View {
        Section {
            ForEach(Array(medications.enumerated()), id: \.element.id) { index, medication in
                Button {
                    if !isReordering { editorMode = .edit(medication) }
                } label: {
                    HStack(spacing: 12) {
                        medicationLabel(medication)
                        Spacer(minLength: 0)
                        if !isReordering {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CloveColors.secondaryText.opacity(0.6))
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(CloveColors.card)
                .contextMenu {
                    Button("Edit", systemImage: "pencil") { editorMode = .edit(medication) }
                    Button(medication.isAsNeeded ? "Track daily" : "Track as needed", systemImage: "calendar") {
                        toggleSchedule(medication)
                    }
                    Button("Stop tracking", systemImage: "pause.circle") { medicationPendingStop = medication }
                    Button("Delete permanently", systemImage: "trash", role: .destructive) { medicationPendingDeletion = medication }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Stop", systemImage: "pause") { medicationPendingStop = medication }
                        .tint(.orange)
                    Button("Edit", systemImage: "pencil") { editorMode = .edit(medication) }
                        .tint(Theme.shared.accent)
                }
                .accessibilityHint(isReordering ? "Drag the handle to reorder" : "Edit medication. Swipe for more actions.")
                .accessibilityAction(named: "Move up") {
                    guard index > 0 else { return }
                    nudge(at: index, delta: -1, isAsNeededSection: asNeeded)
                }
                .accessibilityAction(named: "Move down") {
                    guard index < medications.count - 1 else { return }
                    nudge(at: index, delta: 1, isAsNeededSection: asNeeded)
                }
            }
            .onMove { source, destination in
                if asNeeded { moveAsNeeded(from: source, to: destination) }
                else { moveDaily(from: source, to: destination) }
            }
        } header: {
            HStack {
                Text(title)
                Spacer()
                Text("\(medications.count)").monospacedDigit()
            }
            .font(.subheadline.weight(.medium))
            .textCase(nil)
        } footer: {
            if isReordering { Text("Drag to change the order on Today. Changes save automatically.") }
        }
    }

    private func medicationLabel(_ medication: TrackedMedication) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(medication.name)
                .font(.body.weight(.medium))
                .foregroundStyle(CloveColors.primaryText)
            let detail = MedicationDisplayFormatter.detailLine(dosage: medication.dosage, instructions: medication.instructions)
            if !detail.isEmpty {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(CloveColors.secondaryText)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var stoppedSection: some View {
        Section {
            DisclosureGroup(isExpanded: $stoppedExpanded) {
                ForEach(stoppedMedications) { medication in
                    HStack(spacing: 12) {
                        Button { editorMode = .edit(medication) } label: { medicationLabel(medication) }
                            .buttonStyle(.plain)
                        Spacer(minLength: 0)
                        Button("Resume") { resume(medication) }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.borderless)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Resume \(medication.name)")
                    }
                }
            } label: {
                HStack {
                    Label("Stopped", systemImage: "pause.circle")
                    Spacer()
                    Text("\(stoppedMedications.count)")
                        .foregroundStyle(CloveColors.secondaryText)
                }
            }
            .settingsHighlight(.stoppedMedications, label: "Stopped medications")
        } footer: {
            if stoppedExpanded { Text("Past logs are kept. Resume a medication to show it on Today again.") }
        }
        .listRowBackground(CloveColors.card)
    }

    private func revealStoppedIfNeeded() {
        if settingsHighlight?.anchor == .stoppedMedications { stoppedExpanded = true }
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
    }

    private func toggleReordering() {
        let next: EditMode = isReordering ? .inactive : .active
        if reduceMotion {
            editMode = next
        } else {
            withAnimation(.snappy(duration: 0.25)) {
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
        guard !isEditing, !trimmedName.isEmpty else { return [] }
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
        MedicationEditorForm(
            title: isEditing ? "Edit medication" : "Add medication",
            actionTitle: isEditing ? "Save" : "Add",
            canSave: !trimmedName.isEmpty,
            onSave: save
        ) {
            MedicationDetailsFields(
                name: $name, dosage: $dosage, instructions: $instructions,
                suggestions: matchingSuggestions,
                renameNote: nameChanged ? MedicationTrackingCopy.renameChartNote : nil
            )
            MedicationScheduleControl(selection: Binding(
                get: { isAsNeeded ? 1 : 0 },
                set: { isAsNeeded = $0 == 1 }
            ))
            if let existing = existingMedication {
                Section {
                    if existing.isActive {
                        Button("Stop tracking", systemImage: "pause.circle") { confirmStop = true }
                    } else {
                        Button("Resume tracking", systemImage: "play.circle") {
                            if let id = existing.id, medicationRepo.resumeTracking(id: id) {
                                onFinish("\(existing.name) is active again.")
                                dismiss()
                            }
                        }
                    }
                    Button("Delete medication", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        .foregroundStyle(CloveColors.error)
                } footer: {
                    Text("Stopping keeps your history and lets you resume later.")
                }
                .listRowBackground(CloveColors.card)
            }
        }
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


#Preview {
    NavigationStack {
        MedicationSetupSheet()
    }
}
