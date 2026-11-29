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

            if viewModel.medicationUndoMessage != nil {
                removalBar
            }

            if !hasAnyEntries {
                emptyState
            } else {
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
                addButton
            }
        }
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
            HStack(alignment: .center, spacing: CloveSpacing.small) {
                headerTitle
                Spacer(minLength: 8)
                if showsMarkAllButton {
                    markAllButton
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                headerTitle
                if showsMarkAllButton {
                    markAllButton
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var headerTitle: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: CloveSymbols.medication)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.shared.accent)
                .frame(width: 32, height: 32)
                .background(Theme.shared.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Medications")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                if let status = dailyStatusSummary {
                    HStack(spacing: 4) {
                        if status.allTaken {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                        Text(status.text)
                            .font(.caption.weight(status.allTaken ? .semibold : .medium))
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(status.allTaken ? CloveColors.success : CloveColors.secondaryText)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel(headerAccessibilityLabel)
    }

    private var dailyStatusSummary: (text: String, allTaken: Bool)? {
        let total = viewModel.totalDailyMedicationCount
        let taken = viewModel.takenDailyMedicationCount
        guard total > 0, taken > 0 else { return nil }
        if taken == total {
            return ("All daily taken", true)
        }
        return ("\(taken) of \(total) daily taken", false)
    }

    private var headerAccessibilityLabel: String {
        if let status = dailyStatusSummary {
            return "Medications, \(status.text)"
        }
        return "Medications"
    }

    private var markAllButton: some View {
        Button {
            let count = viewModel.markAllDailyMedicationsTaken(
                keepsUndoUntilDismissed: reduceMotion || voiceOverEnabled
            )
            guard count > 0 else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
                Text("Mark all")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.shared.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(Theme.shared.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mark all daily medications taken")
        .accessibilityHint("Marks every untaken daily medication for this day. You can undo.")
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                viewModel.isViewingToday
                    ? "Track daily prescriptions, as-needed meds, or a one-time dose. Nothing is required."
                    : "No medications were logged for this day."
            )
            .font(.subheadline)
            .foregroundStyle(CloveColors.secondaryText)
            .fixedSize(horizontal: false, vertical: true)

            Button {
                addSheetSchedule = viewModel.isViewingToday ? .everyDay : .justToday
            } label: {
                Label(
                    viewModel.isViewingToday ? "Add medication" : "Log for this day",
                    systemImage: "plus.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.shared.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(Theme.shared.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Choose every day, as needed, or just this day")
        }
    }

    private var addButton: some View {
        Button {
            addSheetSchedule = viewModel.isViewingToday ? .everyDay : .justToday
        } label: {
            Label(
                viewModel.isViewingToday ? "Add medication" : "Log medication",
                systemImage: "plus"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.shared.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Theme.shared.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Choose every day, as needed, or just this day")
    }

    private func groupSection(title: String?, detail: String?, entries: [MedicationAdherence]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                groupLabel(title, detail: detail)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(entries, id: \.rowIdentity) { entry in
                    medicationRowCard(entry)
                }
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
        VStack(alignment: .leading, spacing: 8) {
            ForEach(viewModel.justTodayMedicationEntries, id: \.rowIdentity) { entry in
                VStack(alignment: .leading, spacing: 0) {
                    medicationRowContent(entry)
                    if viewModel.isViewingToday {
                        Divider()
                            .padding(.horizontal, 12)
                        Button {
                            promote(entry)
                        } label: {
                            Label("Make this a daily med", systemImage: "calendar.badge.plus")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.shared.accent)
                                .padding(.horizontal, 12)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Adds \(entry.medicationName) to your every-day medication list")
                    }
                }
                .background(rowSurface(isTaken: entry.wasTaken))
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func medicationRowCard(_ entry: MedicationAdherence) -> some View {
        medicationRowContent(entry)
            .background(rowSurface(isTaken: entry.wasTaken))
            .accessibilityElement(children: .contain)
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
                        .font(.title3)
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
                .padding(.leading, 12)
                .padding(.trailing, hasEditAction(for: entry) ? 4 : 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(detail.isEmpty ? entry.medicationName : "\(entry.medicationName), \(detail)")
            .accessibilityValue(taken ? "Taken" : notTaken)
            .accessibilityHint("Marks whether you took it")
            .accessibilityAddTraits(taken ? .isSelected : [])

            editButton(for: entry)
        }
    }

    private func rowSurface(isTaken: Bool) -> some View {
        RoundedRectangle(cornerRadius: CloveCorners.medium, style: .continuous)
            .fill(isTaken ? CloveColors.success.opacity(0.10) : CloveColors.background.opacity(0.75))
            .overlay(
                RoundedRectangle(cornerRadius: CloveCorners.medium, style: .continuous)
                    .strokeBorder(
                        isTaken ? CloveColors.success.opacity(0.28) : CloveColors.secondaryText.opacity(0.14),
                        lineWidth: 1
                    )
            )
    }

    private func hasEditAction(for entry: MedicationAdherence) -> Bool {
        entry.isJustToday || viewModel.medicationRecord(id: entry.medicationId) != nil
    }

    @ViewBuilder
    private func editButton(for entry: MedicationAdherence) -> some View {
        if entry.isJustToday {
            Button {
                editingJustToday = entry
            } label: {
                Image(systemName: "pencil")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CloveColors.secondaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(entry.medicationName)")
            .accessibilityHint("Opens this day's entry")
        } else if let medication = viewModel.medicationRecord(id: entry.medicationId) {
            Button {
                editingMedication = medication
            } label: {
                Image(systemName: "pencil")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CloveColors.secondaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(entry.medicationName)")
            .accessibilityHint("Opens medication details")
        }
    }

    private func toggle(_ entry: MedicationAdherence) {
        let wasTaken = entry.wasTaken
        if reduceMotion {
            viewModel.toggleMedicationTaken(entry)
        } else {
            withAnimation(.easeInOut(duration: 0.16)) {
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
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: CloveCorners.medium, style: .continuous)
                .fill(Theme.shared.accent.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: CloveCorners.medium, style: .continuous)
                        .strokeBorder(Theme.shared.accent.opacity(0.24), lineWidth: 1)
                )
        )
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

private extension MedicationAdherence {
    var rowIdentity: String {
        if isJustToday {
            return "once:\(medicationName)"
        }
        return "tracked:\(medicationId)"
    }
}

// MARK: - Add Medication Sheet

struct AddMedicationSheet: View {
    private enum Field: Hashable {
        case name, dosage, instructions
    }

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
    @FocusState private var focusedField: Field?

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
        guard focusedField == .name, !query.isEmpty else { return [] }
        let existingNames = Set(viewModel.trackedMedications.map(\.normalizedName))
        return suggestionRepo.getFilteredSuggestions(for: .medications, query: query)
            .filter { suggestion in
                let normalized = TrackedMedication.normalizedName(suggestion)
                return !existingNames.contains(normalized) && normalized != TrackedMedication.normalizedName(query)
            }
            .prefix(5)
            .map { $0 }
    }

    private var primaryButtonTitle: String {
        switch schedule {
        case .everyDay: "Add daily medication"
        case .asNeeded: "Add as-needed medication"
        case .justToday: viewModel.isViewingToday ? "Log for today" : "Log for this day"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Choose how you want to track it. You can change the schedule or pause it anytime.")
                        .font(.subheadline)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Schedule")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                        scheduleButton(.everyDay, title: "Every day", detail: "A daily check on Today", icon: "calendar")
                        scheduleButton(.asNeeded, title: "As needed", detail: "Shown separately for days you take it", icon: "pills")
                        scheduleButton(
                            .justToday,
                            title: viewModel.isViewingToday ? "Just today" : "Just this day",
                            detail: viewModel.isViewingToday ? "Logged once without adding to your list" : "Logged on this day only",
                            icon: "sun.max"
                        )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        MedicationFormField(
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
                        }
                    }

                    MedicationFormField(
                        title: "Dosage",
                        text: $dosage,
                        prompt: "Optional, e.g., 10 mg",
                        submitLabel: schedule == .justToday ? .done : .next,
                        onSubmit: {
                            focusedField = schedule == .justToday ? nil : .instructions
                        }
                    )
                    .focused($focusedField, equals: .dosage)

                    if schedule != .justToday {
                        MedicationFormField(
                            title: "Instructions",
                            text: $instructions,
                            prompt: "Optional, e.g., Take with food",
                            submitLabel: .done,
                            onSubmit: { focusedField = nil }
                        )
                        .focused($focusedField, equals: .instructions)
                    }

                    if let scheduleFootnote {
                        Text(scheduleFootnote)
                            .font(.footnote)
                            .foregroundStyle(CloveColors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(CloveColors.background.ignoresSafeArea())
            .navigationTitle("Add medication")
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
                    Text(primaryButtonTitle)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .tint(Theme.shared.accent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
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
            return "Logged on this day as taken."
        case .everyDay, .asNeeded:
            return viewModel.isViewingToday
                ? nil
                : "This shows on today and later days. This day keeps what you already logged."
        }
    }

    private func scheduleButton(
        _ choice: TodayViewModel.MedicationScheduleChoice,
        title: String,
        detail: String,
        icon: String
    ) -> some View {
        MedicationScheduleOption(
            title: title,
            detail: detail,
            icon: icon,
            isSelected: schedule == choice
        ) {
            if reduceMotion {
                schedule = choice
            } else {
                withAnimation(.easeInOut(duration: 0.16)) {
                    schedule = choice
                }
            }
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
    private enum Field: Hashable {
        case name, dosage, instructions
    }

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
    @FocusState private var focusedField: Field?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 14) {
                        MedicationFormField(
                            title: "Name",
                            text: $name,
                            prompt: "Medication name",
                            submitLabel: .next,
                            onSubmit: { focusedField = .dosage }
                        )
                        .focused($focusedField, equals: .name)

                        if nameChanged {
                            Text(MedicationTrackingCopy.renameChartNote)
                                .font(.footnote)
                                .foregroundStyle(CloveColors.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        MedicationFormField(
                            title: "Dosage",
                            text: $dosage,
                            prompt: "Optional, e.g., 10 mg",
                            submitLabel: .next,
                            onSubmit: { focusedField = .instructions }
                        )
                        .focused($focusedField, equals: .dosage)

                        MedicationFormField(
                            title: "Instructions",
                            text: $instructions,
                            prompt: "Optional, e.g., Take with food",
                            submitLabel: .done,
                            onSubmit: { focusedField = nil }
                        )
                        .focused($focusedField, equals: .instructions)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Schedule")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                        MedicationScheduleOption(
                            title: "Every day",
                            detail: "A daily check on Today",
                            icon: "calendar",
                            isSelected: !asNeeded
                        ) { setAsNeeded(false) }
                        MedicationScheduleOption(
                            title: "As needed",
                            detail: "Shown separately for days you take it",
                            icon: "pills",
                            isSelected: asNeeded
                        ) { setAsNeeded(true) }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Status")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)

                        if medication.isActive {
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
                                if let id = medication.id, viewModel.resumeTrackingMedication(id: id) {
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
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(CloveColors.background.ignoresSafeArea())
            .navigationTitle("Edit medication")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(CloveColors.secondaryText)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .tint(Theme.shared.accent)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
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

    private func setAsNeeded(_ value: Bool) {
        if reduceMotion {
            asNeeded = value
        } else {
            withAnimation(.easeInOut(duration: 0.16)) {
                asNeeded = value
            }
        }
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
    private enum Field: Hashable {
        case name, dosage
    }

    var viewModel: TodayViewModel
    let entry: MedicationAdherence
    var onMakeDaily: ((MedicationAdherence) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    @State private var name = ""
    @State private var dosage = ""
    @State private var showNameTaken = false
    @FocusState private var focusedField: Field?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("This stays on this day only, unless you make it a daily medication.")
                        .font(.subheadline)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    MedicationFormField(
                        title: "Name",
                        text: $name,
                        prompt: "Medication name",
                        submitLabel: .next,
                        onSubmit: { focusedField = .dosage }
                    )
                    .focused($focusedField, equals: .name)

                    MedicationFormField(
                        title: "Dosage",
                        text: $dosage,
                        prompt: "Optional, e.g., 200 mg",
                        submitLabel: .done,
                        onSubmit: { focusedField = nil }
                    )
                    .focused($focusedField, equals: .dosage)

                    VStack(spacing: 10) {
                        if viewModel.isViewingToday, let onMakeDaily {
                            Button {
                                var promoted = entry
                                let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmedName.isEmpty && trimmedName != entry.medicationName {
                                    guard viewModel.updateJustTodayMedication(
                                        originalName: entry.medicationName,
                                        name: trimmedName,
                                        dosage: dosage
                                    ) else {
                                        showNameTaken = true
                                        return
                                    }
                                    promoted.medicationName = trimmedName
                                    promoted.dosage = dosage
                                } else if dosage.trimmingCharacters(in: .whitespacesAndNewlines) != (entry.dosage ?? "") {
                                    _ = viewModel.updateJustTodayMedication(
                                        originalName: entry.medicationName,
                                        name: entry.medicationName,
                                        dosage: dosage
                                    )
                                    promoted.dosage = dosage
                                }
                                dismiss()
                                onMakeDaily(promoted)
                            } label: {
                                Label("Make this a daily med", systemImage: "calendar.badge.plus")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.shared.accent)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        Button(role: .destructive) {
                            viewModel.removeJustTodayMedication(
                                name: entry.medicationName,
                                keepsUndoUntilDismissed: reduceMotion || voiceOverEnabled
                            )
                            dismiss()
                        } label: {
                            Label("Remove from this day", systemImage: "trash")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(CloveColors.background.ignoresSafeArea())
            .navigationTitle(viewModel.isViewingToday ? "Just today" : "Logged for this day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(CloveColors.secondaryText)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if viewModel.updateJustTodayMedication(
                            originalName: entry.medicationName,
                            name: name,
                            dosage: dosage
                        ) {
                            dismiss()
                        } else {
                            showNameTaken = true
                        }
                    }
                    .fontWeight(.semibold)
                    .tint(Theme.shared.accent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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

// MARK: - Shared Medication Form Components

struct MedicationFormField: View {
    let title: String
    @Binding var text: String
    let prompt: String
    var focus: FocusState<Bool>.Binding?
    var submitLabel: SubmitLabel = .done
    var onSubmit: (() -> Void)? = nil

    init(
        title: String,
        text: Binding<String>,
        prompt: String,
        focus: FocusState<Bool>.Binding? = nil,
        submitLabel: SubmitLabel = .done,
        onSubmit: (() -> Void)? = nil
    ) {
        self.title = title
        self._text = text
        self.prompt = prompt
        self.focus = focus
        self.submitLabel = submitLabel
        self.onSubmit = onSubmit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(CloveColors.secondaryText)
            textField
        }
    }

    @ViewBuilder
    private var textField: some View {
        let baseField = TextField(prompt, text: $text)
            .font(.body)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(CloveColors.secondaryText.opacity(0.16), lineWidth: 1)
            )
            .submitLabel(submitLabel)
            .onSubmit { onSubmit?() }
            .accessibilityLabel(title)
        if let focus {
            baseField.focused(focus)
        } else {
            baseField
        }
    }
}

struct MedicationSuggestionList: View {
    let suggestions: [String]
    let onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(suggestions.enumerated()), id: \.element) { index, suggestion in
                Button {
                    onSelect(suggestion)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.footnote)
                            .foregroundStyle(CloveColors.secondaryText)
                            .accessibilityHidden(true)
                        Text(suggestion)
                            .font(.body)
                            .foregroundStyle(CloveColors.primaryText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Use suggestion \(suggestion)")

                if index < suggestions.count - 1 {
                    Divider()
                        .padding(.leading, 14)
                }
            }
        }
        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(CloveColors.secondaryText.opacity(0.16), lineWidth: 1)
        )
    }
}

struct MedicationScheduleOption: View {
    let title: String
    let detail: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(alignment: dynamicTypeSize.isAccessibilitySize ? .top : .center, spacing: 12) {
                if !dynamicTypeSize.isAccessibilitySize {
                    Image(systemName: icon)
                        .font(.body.weight(.medium))
                        .frame(width: 24)
                        .foregroundStyle(isSelected ? Theme.shared.accent : CloveColors.secondaryText)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.shared.accent : CloveColors.secondaryText.opacity(0.45))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(CloveColors.primaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(
                isSelected ? Theme.shared.accent.opacity(0.10) : CloveColors.card,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Theme.shared.accent.opacity(0.45) : CloveColors.secondaryText.opacity(0.12),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview("Medication choices, largest type") {
    VStack(spacing: 12) {
        MedicationFormField(title: "Name", text: .constant("Lisinopril"), prompt: "Medication name")
        MedicationFormField(title: "Dosage", text: .constant(""), prompt: "Optional")
        MedicationScheduleOption(
            title: "Every day",
            detail: "A daily check on Today",
            icon: "calendar",
            isSelected: true,
            action: {}
        )
        MedicationScheduleOption(
            title: "As needed",
            detail: "Shown separately for days you take it",
            icon: "pills",
            isSelected: false,
            action: {}
        )
    }
    .padding()
    .environment(\.dynamicTypeSize, .accessibility5)
}
