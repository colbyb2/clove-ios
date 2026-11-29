import SwiftUI

enum MedicationTrackingCopy {
    static let renameChartNote = "Charts may show the new name as its own line. Earlier days keep the previous name."
    static let stopTrackingMessage = "It leaves Today from now on. Days you already logged stay as they are."
    static let deleteMessage = "This removes it from your medication list. Days you already logged stay as they are."
    static let stoppedMessage = "Tracking is stopped. Resume it when you want it on Today again."
}

struct TodayMedicationsSection: View {
    var viewModel: TodayViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showAdd = false
    @State private var editingMedication: TrackedMedication?
    @State private var editingJustToday: MedicationAdherence?
    @State private var resumeID: Int64?
    @State private var resumeName = ""
    @State private var resumeDosage = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if viewModel.pendingJustTodayRemoval != nil {
                removalBar
            }

            if viewModel.dailyMedicationEntries.isEmpty
                && viewModel.asNeededMedicationEntries.isEmpty
                && viewModel.justTodayMedicationEntries.isEmpty {
                addButton
            } else {
                if !viewModel.dailyMedicationEntries.isEmpty {
                    if showsGroupLabels {
                        groupLabel("Every day")
                    }
                    entryList(viewModel.dailyMedicationEntries)
                }
                if !viewModel.asNeededMedicationEntries.isEmpty {
                    groupLabel("As needed", detail: "Only when you take them.")
                    entryList(viewModel.asNeededMedicationEntries)
                }
                if !viewModel.justTodayMedicationEntries.isEmpty {
                    groupLabel("Just today")
                    justTodayList
                }
                addButton
            }
        }
        .padding(CloveSpacing.medium)
        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: CloveCorners.medium))
        .accessibilityElement(children: .contain)
        .onChange(of: viewModel.pendingJustTodayRemoval?.token) { _, token in
            guard token != nil else { return }
            UIAccessibility.post(notification: .announcement, argument: "Removed. Undo")
        }
        .sheet(isPresented: $showAdd) {
            AddMedicationSheet(viewModel: viewModel)
        }
        .sheet(item: $editingMedication) { medication in
            MedicationEditSheet(viewModel: viewModel, medication: medication)
        }
        .sheet(isPresented: justTodaySheetPresented) {
            if let entry = editingJustToday {
                JustTodayMedicationSheet(viewModel: viewModel, entry: entry)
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
        HStack(spacing: CloveSpacing.small) {
            Image(systemName: CloveSymbols.medication)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.shared.accent)
                .accessibilityHidden(true)
            Text("Medications")
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .foregroundStyle(CloveColors.primaryText)
            Spacer()
        }
        .accessibilityAddTraits(.isHeader)
    }

    private var addButton: some View {
        Button {
            showAdd = true
        } label: {
            Label("Add medication", systemImage: "plus")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.shared.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Choose every day, as needed, or just today")
    }

    private func groupLabel(_ title: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CloveColors.primaryText)
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(CloveColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func entryList(_ entries: [MedicationAdherence]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(entries, id: \.rowIdentity) { entry in
                medicationRow(entry)
            }
        }
    }

    private var justTodayList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(viewModel.justTodayMedicationEntries, id: \.rowIdentity) { entry in
                VStack(alignment: .leading, spacing: 0) {
                    medicationRow(entry)
                    if viewModel.isViewingToday {
                        Button("Make this a daily med") {
                            promote(entry)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.shared.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func medicationRow(_ entry: MedicationAdherence) -> some View {
        HStack(alignment: .center, spacing: 4) {
            nameButton(entry)
            takenCheck(entry)
        }
    }

    @ViewBuilder
    private func nameButton(_ entry: MedicationAdherence) -> some View {
        let dosage = viewModel.dosageLabel(for: entry)
        let label = VStack(alignment: .leading, spacing: 2) {
            Text(entry.medicationName)
                .font(.body.weight(.medium))
                .foregroundStyle(CloveColors.primaryText)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if !dosage.isEmpty {
                Text(dosage)
                    .font(.subheadline)
                    .foregroundStyle(CloveColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)

        if entry.isJustToday {
            Button {
                editingJustToday = entry
            } label: {
                label.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(entry.medicationName)")
            .accessibilityHint("Opens this day's entry")
        } else if let medication = viewModel.medicationRecord(id: entry.medicationId) {
            Button {
                editingMedication = medication
            } label: {
                label.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(entry.medicationName)")
            .accessibilityHint("Opens medication details")
        } else {
            label
                .accessibilityElement(children: .combine)
                .accessibilityLabel(dosage.isEmpty ? entry.medicationName : "\(entry.medicationName), \(dosage)")
        }
    }

    private func takenCheck(_ entry: MedicationAdherence) -> some View {
        let taken = entry.wasTaken
        let notTaken = (entry.isAsNeeded || entry.isJustToday) ? "Not logged" : "Not taken"
        return Button {
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.toggleMedicationTaken(entry)
                }
            } else {
                viewModel.toggleMedicationTaken(entry)
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            Image(systemName: taken ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(taken ? Theme.shared.accent : CloveColors.secondaryText)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.medicationName)
        .accessibilityValue(taken ? "Taken" : notTaken)
        .accessibilityHint("Marks whether you took it")
        .accessibilityAddTraits(taken ? .isSelected : [])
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
        HStack(spacing: 12) {
            Text("Removed.")
                .font(.body)
                .foregroundStyle(CloveColors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Undo") {
                viewModel.undoJustTodayRemoval()
            }
            .font(.body.weight(.semibold))
            .frame(minHeight: 44)
            .accessibilityLabel("Undo")
            .accessibilityHint("Puts the medication back on this day")
            if viewModel.pendingJustTodayRemoval?.staysUntilDismissed == true {
                Button("Dismiss") {
                    viewModel.dismissJustTodayRemoval()
                }
                .font(.body)
                .frame(minHeight: 44)
                .accessibilityHint("Leaves the medication off this day")
            }
        }
        .accessibilityElement(children: .contain)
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

struct AddMedicationSheet: View {
    var viewModel: TodayViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var schedule: TodayViewModel.MedicationScheduleChoice = .everyDay
    @State private var name = ""
    @State private var dosage = ""
    @State private var instructions = ""
    @State private var resumeID: Int64?
    @State private var resumeName = ""
    @State private var duplicateName: String?
    @FocusState private var nameFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Every day, as needed, or just this day. You can change this later.")
                        .font(.subheadline)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 8) {
                        scheduleButton(.everyDay, title: "Every day", detail: "A check on Today", icon: "calendar")
                        scheduleButton(.asNeeded, title: "As needed", detail: "Only when you take it", icon: "pills")
                        scheduleButton(.justToday, title: "Just today", detail: "Only this day", icon: "sun.max")
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Name")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                        TextField("Medication name", text: $name)
                            .font(.body)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(CloveColors.background, in: RoundedRectangle(cornerRadius: 12))
                            .focused($nameFocused)
                            .submitLabel(.done)
                            .accessibilityLabel("Medication name")
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Dosage")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                        TextField("Optional", text: $dosage)
                            .font(.body)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(CloveColors.background, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel("Dosage, optional")
                    }

                    if schedule != .justToday {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Instructions")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CloveColors.secondaryText)
                            TextField("Optional", text: $instructions)
                                .font(.body)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(CloveColors.background, in: RoundedRectangle(cornerRadius: 12))
                                .accessibilityLabel("Instructions, optional")
                        }
                    }

                    Text(scheduleFootnote)
                        .font(.footnote)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
            .background(CloveColors.background.ignoresSafeArea())
            .navigationTitle("Add medication")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(CloveColors.secondaryText)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) {
                    Text("Add medication")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.shared.accent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(CloveColors.background)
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

    private var scheduleFootnote: String {
        switch schedule {
        case .justToday:
            return "Logged on this day as taken."
        case .everyDay, .asNeeded:
            return viewModel.isViewingToday
                ? "It will be here whenever you open Today."
                : "This shows on today and later days. This day keeps what you already logged."
        }
    }

    private func scheduleButton(
        _ choice: TodayViewModel.MedicationScheduleChoice,
        title: String,
        detail: String,
        icon: String
    ) -> some View {
        let selected = schedule == choice
        return Button {
            schedule = choice
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .frame(width: 24)
                    .foregroundStyle(selected ? Theme.shared.accent : CloveColors.secondaryText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(CloveColors.secondaryText)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.shared.accent : CloveColors.secondaryText.opacity(0.45))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(CloveColors.primaryText)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                selected ? Theme.shared.accent.opacity(0.1) : CloveColors.card,
                in: RoundedRectangle(cornerRadius: 12)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func save() {
        switch viewModel.addMedication(
            name: name,
            dosage: dosage,
            instructions: schedule == .justToday ? "" : instructions,
            schedule: schedule
        ) {
        case .saved, .loggedForThisDay:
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
        if viewModel.confirmResume(id: id, dosage: dosage, asNeeded: asNeeded) {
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

struct MedicationEditSheet: View {
    var viewModel: TodayViewModel
    let medication: TrackedMedication
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var dosage = ""
    @State private var instructions = ""
    @State private var asNeeded = false
    @State private var confirmStop = false
    @State private var confirmDelete = false
    @State private var showNameTaken = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    field("Name", text: $name, prompt: "Medication name")
                    if nameChanged {
                        Text(MedicationTrackingCopy.renameChartNote)
                            .font(.footnote)
                            .foregroundStyle(CloveColors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    field("Dosage", text: $dosage, prompt: "Optional")
                    field("Instructions", text: $instructions, prompt: "Optional")

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Schedule")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                        scheduleChoice(title: "Every day", selected: !asNeeded) { asNeeded = false }
                        scheduleChoice(title: "As needed", selected: asNeeded) { asNeeded = true }
                    }

                    if medication.isActive {
                        Button("Stop tracking") { confirmStop = true }
                            .font(.body.weight(.semibold))
                            .foregroundStyle(CloveColors.primaryText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12))
                    } else {
                        Text(MedicationTrackingCopy.stoppedMessage)
                            .font(.footnote)
                            .foregroundStyle(CloveColors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Resume") {
                            if let id = medication.id, viewModel.resumeTrackingMedication(id: id) {
                                dismiss()
                            }
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.shared.accent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12))
                    }

                    Button("Delete permanently", role: .destructive) { confirmDelete = true }
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(20)
            }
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
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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

    private func field(_ title: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(CloveColors.secondaryText)
            TextField(prompt, text: text)
                .font(.body)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(title)
        }
    }

    private func scheduleChoice(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.body.weight(.semibold))
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.shared.accent : CloveColors.secondaryText.opacity(0.45))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(CloveColors.primaryText)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                selected ? Theme.shared.accent.opacity(0.1) : CloveColors.card,
                in: RoundedRectangle(cornerRadius: 12)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            dismiss()
        } else {
            showNameTaken = true
        }
    }
}

struct JustTodayMedicationSheet: View {
    var viewModel: TodayViewModel
    let entry: MedicationAdherence
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    @State private var name = ""
    @State private var dosage = ""
    @State private var showNameTaken = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("This stays on this day only, unless you make it a daily med.")
                        .font(.subheadline)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Name")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                        TextField("Medication name", text: $name)
                            .font(.body)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Dosage")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                        TextField("Optional", text: $dosage)
                            .font(.body)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel("Dosage, optional")
                    }

                    Button("Remove from this day", role: .destructive) {
                        viewModel.removeJustTodayMedication(
                            name: entry.medicationName,
                            keepsUndoUntilDismissed: reduceMotion || voiceOverEnabled
                        )
                        dismiss()
                    }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(20)
            }
            .background(CloveColors.background.ignoresSafeArea())
            .navigationTitle("Just today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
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
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
