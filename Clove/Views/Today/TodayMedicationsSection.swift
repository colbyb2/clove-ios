import SwiftUI

enum MedicationTrackingCopy {
    static let renameChartNote = "Charts may show the new name as its own line. Earlier days keep the previous name."
    static let stopTrackingMessage = "It leaves Today from now on. Days you already logged stay as they are."
    static let deleteMessage = "This removes it from your medication list. Days you already logged stay as they are."
    static let stoppedMessage = "Tracking is stopped. Resume it when you want it on Today again."
    static let stopVsDeleteCaption = "Stopping hides a medication from Today and lets you resume it later. Deleting removes it from your list while keeping past daily logs."
}

struct TodayMedicationsSection: View {
    var viewModel: TodayViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @AppStorage(Constants.TODAY_MEDICATIONS_COLLAPSED) private var isCollapsed = false

    @State private var addSheetSchedule: TodayViewModel.MedicationScheduleChoice?
    @State private var editingMedication: TrackedMedication?
    @State private var editingJustToday: MedicationAdherence?
    @State private var resumeID: Int64?
    @State private var resumeName = ""
    @State private var resumeDosage = ""

    private var hasAnyEntries: Bool {
        !viewModel.dailyMedicationEntries.isEmpty
            || !viewModel.asNeededMedicationEntries.isEmpty
            || !viewModel.justTodayMedicationEntries.isEmpty
    }

    private var showsMarkAllButton: Bool {
        viewModel.canMarkAllDailyMedications && viewModel.dailyMedicationEntries.count > 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if !isCollapsed {
                medicationList
                    .transition(.opacity)
            }
            if viewModel.medicationUndoMessage != nil {
                removalBar
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: viewModel.medicationUndoMessage != nil)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: viewModel.dailyMedicationEntries.count)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: viewModel.asNeededMedicationEntries.count)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: viewModel.justTodayMedicationEntries.count)
        .padding(CloveSpacing.medium)
        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: CloveCorners.medium, style: .continuous))
        .accessibilityElement(children: .contain)
        .onChange(of: viewModel.medicationUndoToken) { _, token in
            guard token != nil, let message = viewModel.medicationUndoMessage else { return }
            AccessibilityNotification.Announcement("\(message) Undo").post()
        }
        .sheet(isPresented: addSheetPresented) {
            AddMedicationSheet(
                viewModel: viewModel,
                initialSchedule: addSheetSchedule ?? (viewModel.isViewingToday ? .everyDay : .justToday)
            )
        }
        .sheet(item: $editingMedication) { medication in
            MedicationEditSheet(viewModel: viewModel, medication: medication)
        }
        .sheet(isPresented: justTodaySheetPresented) {
            if let entry = editingJustToday {
                JustTodayMedicationSheet(viewModel: viewModel, entry: entry) { promotedEntry in
                    promote(promotedEntry)
                }
            }
        }
        .alert("Resume \(resumeName)?", isPresented: resumeAlertPresented) {
            Button("Resume") {
                let id = resumeID
                let dosage = resumeDosage
                clearResumeOffer()
                if let id {
                    _ = viewModel.confirmResume(id: id, dosage: dosage, asNeeded: false)
                }
            }
            Button("Cancel", role: .cancel) { clearResumeOffer() }
        } message: {
            Text("This medication is stopped. Resume it instead of adding another copy.")
        }
    }

    @ViewBuilder
    private var medicationList: some View {
        if !hasAnyEntries {
            emptyState
        } else {
            VStack(alignment: .leading, spacing: 14) {
                if !viewModel.dailyMedicationEntries.isEmpty {
                    groupSection(
                        title: showsGroupLabels ? "Every day" : nil,
                        detail: nil,
                        entries: viewModel.dailyMedicationEntries
                    )
                }
                if !viewModel.asNeededMedicationEntries.isEmpty {
                    groupSection(
                        title: "As needed",
                        detail: "Only when you take them",
                        entries: viewModel.asNeededMedicationEntries
                    )
                }
                if !viewModel.justTodayMedicationEntries.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        groupLabel(viewModel.isViewingToday ? "Just today" : "Logged for this day")
                        justTodayList
                    }
                }
            }
        }
    }

    private var showsGroupLabels: Bool {
        let groups = [
            !viewModel.dailyMedicationEntries.isEmpty,
            !viewModel.asNeededMedicationEntries.isEmpty,
            !viewModel.justTodayMedicationEntries.isEmpty
        ].filter { $0 }.count
        return groups > 1
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                headerTitle
                Spacer(minLength: 4)
                if showsMarkAllButton { markAllButton }
                addButton
                collapseButton
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    headerTitle
                    Spacer(minLength: 0)
                    addButton
                    collapseButton
                }
                if showsMarkAllButton { markAllButton }
            }
        }
    }

    private var collapseHint: String {
        isCollapsed ? "Show medications" : "Hide medications"
    }

    private func toggleCollapsed() {
        if reduceMotion {
            isCollapsed.toggle()
        } else {
            withAnimation(.snappy(duration: 0.25)) { isCollapsed.toggle() }
        }
    }

    private var collapseButton: some View {
        Button(action: toggleCollapsed) {
            Image(systemName: "chevron.down")
                .font(.body.weight(.semibold))
                .foregroundStyle(CloveColors.secondaryText)
                .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(MedicationPressStyle())
        .accessibilityLabel(collapseHint)
        .accessibilityHint(isCollapsed ? "Shows the medication list" : "Hides the medication list")
    }

    private var headerTitle: some View {
        Button(action: toggleCollapsed) {
            headerTitleContent
                .contentShape(Rectangle())
        }
        .buttonStyle(MedicationPressStyle())
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
        .accessibilityHint(collapseHint)
    }

    private var headerTitleContent: some View {
        HStack(spacing: 10) {
            Image(systemName: CloveSymbols.medication)
                .font(.title3)
                .foregroundStyle(Theme.shared.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Medications")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(CloveColors.primaryText)
                if let status = dailyStatusSummary {
                    Text(status.text)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(status.allTaken ? CloveColors.success : CloveColors.secondaryText)
                        .contentTransition(.numericText())
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var addButton: some View {
        Button {
            addSheetSchedule = viewModel.isViewingToday ? .everyDay : .justToday
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(Theme.shared.accent)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(MedicationPressStyle())
        .accessibilityLabel("Add medication")
    }

    private var dailyStatusSummary: (text: String, allTaken: Bool)? {
        let total = viewModel.totalDailyMedicationCount
        let taken = viewModel.takenDailyMedicationCount
        guard total > 0 else { return nil }
        if taken == total {
            return ("All daily medications taken", true)
        }
        return ("\(taken) of \(total) taken", false)
    }

    private var markAllButton: some View {
        Button {
            let count = viewModel.markAllDailyMedicationsTaken(keepsUndoUntilDismissed: reduceMotion || voiceOverEnabled)
            if count > 0 { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        } label: {
            Text("Mark all")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.shared.accent)
                .frame(minHeight: 44)
        }
        .buttonStyle(MedicationPressStyle())
        .accessibilityLabel("Mark all daily medications taken")
        .accessibilityHint("Marks every untaken daily medication for this day. You can undo.")
    }

    private var emptyState: some View {
        Text(viewModel.isViewingToday ? "Add daily or as-needed medications with +." : "No medications logged for this day.")
            .font(.subheadline)
            .foregroundStyle(CloveColors.secondaryText)
            .padding(.bottom, 4)
    }

    private func groupSection(title: String?, detail: String?, entries: [MedicationAdherence]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                groupLabel(title)
                    .padding(.bottom, 4)
            }
            let rows = MedicationRow.rows(for: entries)
            ForEach(rows) { row in
                medicationRowContent(row.entry)
                if row.index < rows.count - 1 { Divider().padding(.leading, 38) }
            }
        }
    }

    private func groupLabel(_ title: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CloveColors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(CloveColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var justTodayList: some View {
        VStack(spacing: 0) {
            let rows = MedicationRow.rows(for: viewModel.justTodayMedicationEntries)
            ForEach(rows) { row in
                medicationRowContent(row.entry)
                if row.index < rows.count - 1 { Divider().padding(.leading, 38) }
            }
        }
    }

    private func medicationRowContent(_ entry: MedicationAdherence) -> some View {
        let taken = entry.wasTaken
        let detail = viewModel.detailSummary(for: entry)
        let notTaken = (entry.isAsNeeded || entry.isJustToday) ? "Not logged" : "Not taken"

        return HStack(alignment: .center, spacing: 4) {
            Button {
                toggle(entry)
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: taken ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24, weight: .light))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .foregroundStyle(taken ? CloveColors.success : CloveColors.secondaryText.opacity(0.65))
                        .frame(width: 26, alignment: .center)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.medicationName)
                            .font(.body.weight(.medium))
                            .foregroundStyle(CloveColors.primaryText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if !detail.isEmpty {
                            Text(detail)
                                .font(.subheadline)
                                .foregroundStyle(CloveColors.secondaryText)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(MedicationPressStyle())
            .accessibilityLabel(detail.isEmpty ? entry.medicationName : "\(entry.medicationName), \(detail)")
            .accessibilityValue(taken ? "Taken" : notTaken)
            .accessibilityHint("Marks whether you took it")
            .accessibilityAddTraits(taken ? .isSelected : [])

            editButton(for: entry)
        }
    }

    @ViewBuilder
    private func editButton(for entry: MedicationAdherence) -> some View {
        if entry.isJustToday || viewModel.medicationRecord(id: entry.medicationId) != nil {
            Menu {
                Button("Edit details", systemImage: "pencil") {
                    if entry.isJustToday { editingJustToday = entry }
                    else { editingMedication = viewModel.medicationRecord(id: entry.medicationId) }
                }
                if entry.isJustToday && viewModel.isViewingToday {
                    Button("Track daily", systemImage: "calendar.badge.plus") { promote(entry) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body)
                    .foregroundStyle(CloveColors.secondaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Options for \(entry.medicationName)")
        }
    }

    private func toggle(_ entry: MedicationAdherence) {
        let wasTaken = entry.wasTaken
        if reduceMotion {
            viewModel.toggleMedicationTaken(entry)
        } else {
            withAnimation(.snappy(duration: 0.24)) {
                viewModel.toggleMedicationTaken(entry)
            }
        }
        let style: UIImpactFeedbackGenerator.FeedbackStyle = wasTaken ? .light : .medium
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    private func promote(_ entry: MedicationAdherence) {
        switch viewModel.makeJustTodayMedicationDaily(name: entry.medicationName) {
        case .offerResume(let id, let name):
            resumeID = id
            resumeName = name
            resumeDosage = entry.dosage ?? ""
        default:
            break
        }
    }

    private var addSheetPresented: Binding<Bool> {
        Binding(
            get: { addSheetSchedule != nil },
            set: { if !$0 { addSheetSchedule = nil } }
        )
    }

    private var resumeAlertPresented: Binding<Bool> {
        Binding(
            get: { resumeID != nil },
            set: { if !$0 { clearResumeOffer() } }
        )
    }

    private var justTodaySheetPresented: Binding<Bool> {
        Binding(
            get: { editingJustToday != nil },
            set: { if !$0 { editingJustToday = nil } }
        )
    }

    private func clearResumeOffer() {
        resumeID = nil
        resumeName = ""
        resumeDosage = ""
    }

    private var removalBar: some View {
        let message = viewModel.medicationUndoMessage ?? ""
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                undoActions
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    undoActions
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var undoActions: some View {
        Button("Undo") {
            if viewModel.pendingDailyMark != nil {
                viewModel.undoMarkAllDailyMedications()
            } else {
                viewModel.undoJustTodayRemoval()
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.shared.accent)
        .frame(minHeight: 44)
        .accessibilityLabel("Undo")

        if viewModel.medicationUndoStaysUntilDismissed {
            Button("Dismiss") {
                viewModel.dismissJustTodayRemoval()
            }
            .font(.subheadline)
            .foregroundStyle(CloveColors.secondaryText)
            .frame(minHeight: 44)
        }
    }
}

/// One row of the Medications card with an id that is unique within its list.
/// Logs saved by 1.7 can hold the same one-time medication twice on a day, or two rows
/// for one tracked id; duplicate ForEach ids are undefined behavior in SwiftUI.
struct MedicationRow: Identifiable, Equatable {
    let id: String
    let index: Int
    let entry: MedicationAdherence

    static func rows(for entries: [MedicationAdherence]) -> [MedicationRow] {
        var used: Set<String> = []
        return entries.enumerated().map { index, entry in
            let base = entry.isJustToday ? "once:\(entry.medicationName)" : "tracked:\(entry.medicationId)"
            // The first occurrence keeps the stable id so row animations are unchanged.
            var id = base
            var suffix = 1
            while used.contains(id) {
                id = "\(base)#\(suffix)"
                suffix += 1
            }
            used.insert(id)
            return MedicationRow(id: id, index: index, entry: entry)
        }
    }
}

// MARK: - Add Medication Sheet

struct AddMedicationSheet: View {
    var viewModel: TodayViewModel
    let initialSchedule: TodayViewModel.MedicationScheduleChoice
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var schedule: TodayViewModel.MedicationScheduleChoice
    @State private var name = ""
    @State private var dosage = ""
    @State private var instructions = ""
    @State private var resumeID: Int64?
    @State private var resumeName = ""
    @State private var duplicateName: String?

    private let suggestionRepo = SuggestionRepository.shared

    init(
        viewModel: TodayViewModel,
        initialSchedule: TodayViewModel.MedicationScheduleChoice = .everyDay
    ) {
        self.viewModel = viewModel
        self.initialSchedule = initialSchedule
        self._schedule = State(initialValue: initialSchedule)
    }

    private var matchingSuggestions: [String] {
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let existingNames = Set(viewModel.trackedMedications.map(\.normalizedName))
        return suggestionRepo.getFilteredSuggestions(for: .medications, query: query)
            .filter { suggestion in
                let normalized = TrackedMedication.normalizedName(suggestion)
                return !existingNames.contains(normalized) && normalized != TrackedMedication.normalizedName(query)
            }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        MedicationEditorForm(
            title: "Add medication", actionTitle: schedule == .justToday ? "Log" : "Add",
            canSave: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, onSave: save
        ) {
            MedicationDetailsFields(
                name: $name, dosage: $dosage, instructions: $instructions,
                showsInstructions: schedule != .justToday, suggestions: matchingSuggestions
            )
            MedicationScheduleControl(
                selection: Binding(
                    get: {
                        switch schedule { case .everyDay: 0; case .asNeeded: 1; case .justToday: 2 }
                    },
                    set: { value in
                        if reduceMotion {
                            schedule = value == 0 ? .everyDay : value == 1 ? .asNeeded : .justToday
                        } else {
                            withAnimation(.snappy(duration: 0.22)) {
                                schedule = value == 0 ? .everyDay : value == 1 ? .asNeeded : .justToday
                            }
                        }
                    }
                ),
                includesOnce: true,
                onceTitle: viewModel.isViewingToday ? "Just today" : "This day",
                additionalNote: scheduleFootnote
            )
        }
        .alert("Resume \(resumeName)?", isPresented: resumePresented) {
            Button("Resume") { confirmResume() }
            Button("Cancel", role: .cancel) { resumeID = nil }
        } message: {
            Text("This medication is stopped. Resume it instead of adding another copy.")
        }
        .alert("Already on your list", isPresented: duplicatePresented) {
            Button("OK", role: .cancel) { duplicateName = nil }
        } message: {
            Text("\(duplicateName ?? "This medication") is already on your list.")
        }
    }

    private var scheduleFootnote: String? {
        switch schedule {
        case .justToday:
            return nil
        case .everyDay, .asNeeded:
            return viewModel.isViewingToday
                ? nil
                : "This shows on today and later days. This day keeps what you already logged."
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        switch viewModel.addMedication(
            name: name,
            dosage: dosage,
            instructions: schedule == .justToday ? "" : instructions,
            schedule: schedule
        ) {
        case .saved, .loggedForThisDay:
            if !trimmedName.isEmpty {
                suggestionRepo.addSuggestion(trimmedName, for: .medications)
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            dismiss()
        case .alreadyTracking(let existing):
            duplicateName = existing
        case .offerResume(let id, let existing):
            resumeID = id
            resumeName = existing
        case .failed:
            break
        }
    }

    private func confirmResume() {
        guard let id = resumeID else { return }
        let asNeeded = schedule == .asNeeded
        if viewModel.confirmResume(
            id: id,
            dosage: dosage,
            instructions: schedule == .justToday ? "" : instructions,
            asNeeded: asNeeded
        ) {
            dismiss()
        }
        resumeID = nil
    }

    private var resumePresented: Binding<Bool> {
        Binding(get: { resumeID != nil }, set: { if !$0 { resumeID = nil } })
    }

    private var duplicatePresented: Binding<Bool> {
        Binding(get: { duplicateName != nil }, set: { if !$0 { duplicateName = nil } })
    }
}

// MARK: - Edit Tracked Medication Sheet

struct MedicationEditSheet: View {
    var viewModel: TodayViewModel
    let medication: TrackedMedication
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var name = ""
    @State private var dosage = ""
    @State private var instructions = ""
    @State private var asNeeded = false
    @State private var confirmStop = false
    @State private var confirmDelete = false
    @State private var showNameTaken = false

    var body: some View {
        MedicationEditorForm(
            title: "Edit medication", actionTitle: "Save",
            canSave: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, onSave: save
        ) {
            MedicationDetailsFields(
                name: $name, dosage: $dosage, instructions: $instructions,
                renameNote: nameChanged ? MedicationTrackingCopy.renameChartNote : nil
            )
            MedicationScheduleControl(selection: Binding(
                get: { asNeeded ? 1 : 0 }, set: { asNeeded = $0 == 1 }
            ))
            Section {
                if medication.isActive {
                    Button("Stop tracking", systemImage: "pause.circle") { confirmStop = true }
                } else {
                    Button("Resume tracking", systemImage: "play.circle") {
                        if let id = medication.id, viewModel.resumeTrackingMedication(id: id) { dismiss() }
                    }
                }
                Button("Delete medication", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        .foregroundStyle(CloveColors.error)
            } footer: {
                Text("Stopping keeps your history and lets you resume later.")
            }
            .listRowBackground(CloveColors.card)
        }
        .onAppear {
            name = medication.name
            dosage = medication.dosage
            instructions = medication.instructions
            asNeeded = medication.isAsNeeded
        }
        .alert("Stop tracking?", isPresented: $confirmStop) {
            Button("Stop tracking") {
                if let id = medication.id, viewModel.stopTrackingMedication(id: id) {
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(MedicationTrackingCopy.stopTrackingMessage)
        }
        .alert("Delete permanently?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if let id = medication.id, viewModel.deleteMedication(id: id) {
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(MedicationTrackingCopy.deleteMessage)
        }
        .alert("Already on your list", isPresented: $showNameTaken) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Another medication already uses that name.")
        }
    }

    private var nameChanged: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != medication.name
    }

    private func save() {
        guard let id = medication.id else { return }
        if viewModel.updateTrackedMedication(
            id: id,
            name: name,
            dosage: dosage,
            instructions: instructions,
            isAsNeeded: asNeeded
        ) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismiss()
        } else {
            showNameTaken = true
        }
    }
}

// MARK: - Edit Just-Today Medication Sheet

struct JustTodayMedicationSheet: View {
    var viewModel: TodayViewModel
    let entry: MedicationAdherence
    var onMakeDaily: ((MedicationAdherence) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    @State private var name = ""
    @State private var dosage = ""
    @State private var showNameTaken = false

    private func makeDaily() {
        guard let onMakeDaily else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let changed = trimmed != entry.medicationName || dosage != (entry.dosage ?? "")
        if changed && !viewModel.updateJustTodayMedication(originalName: entry.medicationName, name: trimmed, dosage: dosage) {
            showNameTaken = true
            return
        }
        var promoted = entry
        promoted.medicationName = trimmed
        promoted.dosage = dosage
        dismiss()
        onMakeDaily(promoted)
    }

    var body: some View {
        MedicationEditorForm(
            title: viewModel.isViewingToday ? "Just today" : "Logged for this day",
            actionTitle: "Save", canSave: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            onSave: {
                if viewModel.updateJustTodayMedication(originalName: entry.medicationName, name: name, dosage: dosage) {
                    dismiss()
                } else { showNameTaken = true }
            }
        ) {
            MedicationDetailsFields(name: $name, dosage: $dosage, instructions: .constant(""), showsInstructions: false)
            Section {
                if viewModel.isViewingToday && onMakeDaily != nil {
                    Button("Track daily", systemImage: "calendar.badge.plus", action: makeDaily)
                }
                Button("Remove from this day", systemImage: "trash", role: .destructive) {
                    viewModel.removeJustTodayMedication(name: entry.medicationName, keepsUndoUntilDismissed: reduceMotion || voiceOverEnabled)
                    dismiss()
                }
            } footer: {
                Text("This entry stays on this day only.")
            }
            .listRowBackground(CloveColors.card)
        }
        .onAppear {
            name = entry.medicationName
            dosage = entry.dosage ?? ""
        }
        .alert("Already on this day", isPresented: $showNameTaken) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("This day already has a medication with that name.")
        }
    }
}
