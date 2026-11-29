import SwiftUI
import UniformTypeIdentifiers

struct DataImportView: View {
    let mode: RestoreSource

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var backupFlow = CloveBackupFlow()
    @State private var showFilePicker = false
    @State private var selectedFileURL: URL?
    @State private var selectedFileName: String = ""
    @State private var showConfirmation = false
    @State private var isImporting = false
    @State private var importProgress: Double = 0.0
    @State private var importResult: ImportResult?
    @State private var archiveResult: CloveArchiveRestoreResult?
    @State private var importError: ImportError?
    @State private var archiveErrorMessage: String?
    @State private var importCompleted = false
    @State private var recoveryCheckpointURL: URL?
    @State private var nudgeState = PostImportBackupNudgeState()

    private let importManager = DataImportManager.shared

    init(mode: RestoreSource = .cloveBackup) {
        self.mode = mode
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: CloveSpacing.large) {
                    headerSection

                    if !importCompleted {
                        howItWorksSection
                        safetyNoticeSection
                    }

                    if !isImporting && !importCompleted {
                        if selectedFileURL == nil {
                            fileSelectionSection
                        } else {
                            selectedFileSection
                        }
                    }

                    if showConfirmation && !isImporting && !importCompleted {
                        confirmationSection
                    }

                    if isImporting {
                        importProgressSection
                    }

                    if importCompleted {
                        if nudgeState.isPresented {
                            PostImportBackupNudgeCard(
                                isCreatingBackup: backupFlow.isCreatingBackup,
                                onBackUpNow: triggerNudgeBackup,
                                onNotNow: dismissNudge
                            )
                        } else if backupFlow.isCreatingBackup {
                            backupInProgressBanner
                        }

                        importResultSection
                    }
                }
                .padding(CloveSpacing.medium)
            }

            if !isImporting && !importCompleted {
                actionBar
            }
        }
        .background(CloveColors.background)
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: allowedContentTypes,
            allowsMultipleSelection: false
        ) { result in
            handleFileSelection(result)
        }
        .cloveBackupPresentation(backupFlow)
    }

    // MARK: - Mode Configuration

    private var navigationTitle: String {
        switch mode {
        case .cloveBackup:
            return YourDataCopy.restoreFromBackupTitle
        case .legacyCSV:
            return "Older CSV Export"
        }
    }

    private var allowedContentTypes: [UTType] {
        switch mode {
        case .cloveBackup:
            var types: [UTType] = [.json]
            if let cloveType = UTType(filenameExtension: "clove") {
                types.insert(cloveType, at: 0)
            }
            return types
        case .legacyCSV:
            return [.commaSeparatedText]
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        HStack(alignment: .top, spacing: CloveSpacing.medium) {
            Image(systemName: mode == .cloveBackup ? "arrow.counterclockwise.circle.fill" : "doc.text")
                .font(.title2)
                .foregroundStyle(mode == .cloveBackup ? Theme.shared.accent : CloveColors.secondaryText)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(mode == .cloveBackup ? YourDataCopy.restoreFromBackupTitle : YourDataCopy.legacyCSVRestoreTitle)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Text(headerSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(CloveColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var headerSubtitle: String {
        switch mode {
        case .cloveBackup:
            return "Restore everything you've tracked and your settings from a Clove backup file."
        case .legacyCSV:
            return "For CSV files exported from older versions of Clove. If you have a Clove backup, use Restore from a backup instead."
        }
    }

    private var howItWorksSection: some View {
        VStack(alignment: .leading, spacing: CloveSpacing.medium) {
            Text("How it works")
                .font(.headline)
                .foregroundStyle(CloveColors.primaryText)

            VStack(alignment: .leading, spacing: CloveSpacing.small) {
                switch mode {
                case .cloveBackup:
                    HowItWorksStep(
                        number: 1,
                        title: "Choose a Clove backup",
                        description: "Select your Clove backup file from Files or iCloud Drive."
                    )
                    HowItWorksStep(
                        number: 2,
                        title: "Safety checkpoint",
                        description: "Clove verifies the file and saves a recovery backup of your current data first."
                    )
                    HowItWorksStep(
                        number: 3,
                        title: "Restore everything",
                        description: "Your logs, symptoms, medications, sleep, cycle data, custom metrics, and settings are restored."
                    )
                case .legacyCSV:
                    HowItWorksStep(
                        number: 1,
                        title: "Choose an older CSV file",
                        description: "Select a CSV spreadsheet previously exported from Clove."
                    )
                    HowItWorksStep(
                        number: 2,
                        title: "Safety checkpoint",
                        description: "Clove saves and verifies a full Clove backup of your current data before making changes."
                    )
                    HowItWorksStep(
                        number: 3,
                        title: "Restore supported records",
                        description: "Daily logs, meals, activities, bowel movements, and symptom ratings are restored, and any unrecognized columns are reported."
                    )
                }
            }
        }
    }

    private var safetyNoticeSection: some View {
        VStack(alignment: .leading, spacing: CloveSpacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: CloveSpacing.small) {
                Image(systemName: "info.circle.fill")
                    .font(.body)
                    .foregroundStyle(Theme.shared.accent)
                    .accessibilityHidden(true)

                Text(mode == .cloveBackup ? "Before restoring" : "What a CSV export can't restore")
                    .font(.headline)
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(safetyNoticeText)
                .font(.subheadline)
                .foregroundStyle(CloveColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(CloveSpacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CloveCorners.medium)
                .fill(CloveColors.card)
                .overlay(
                    RoundedRectangle(cornerRadius: CloveCorners.medium)
                        .stroke(Theme.shared.accent.opacity(0.22), lineWidth: 1)
                )
        )
        .accessibilityElement(children: .combine)
    }

    private var safetyNoticeText: String {
        switch mode {
        case .cloveBackup:
            return "Restoring replaces your existing Clove data and settings with the contents of the backup. Clove creates and verifies a recovery backup before replacement begins."
        case .legacyCSV:
            return "CSV files don't include sleep, cycle data, custom metrics, medication history, reminders, or app settings. Use a Clove backup whenever you have one."
        }
    }

    private var fileSelectionSection: some View {
        VStack(alignment: .leading, spacing: CloveSpacing.medium) {
            Text(mode == .cloveBackup ? "Select backup" : "Select CSV file")
                .font(.headline)
                .foregroundStyle(CloveColors.primaryText)

            Button {
                showFilePicker = true
            } label: {
                HStack(spacing: CloveSpacing.medium) {
                    Image(systemName: "doc.badge.plus")
                        .font(.title3)
                        .foregroundStyle(Theme.shared.accent)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode == .cloveBackup ? "Choose Clove backup" : "Choose CSV file")
                            .font(.body.weight(.medium))
                            .foregroundStyle(CloveColors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(mode == .cloveBackup ? "Select a Clove backup file from Files or iCloud Drive" : "Select a CSV file exported from an older version of Clove")
                            .font(.subheadline)
                            .foregroundStyle(CloveColors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CloveColors.secondaryText)
                        .accessibilityHidden(true)
                }
                .padding(CloveSpacing.medium)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: CloveCorners.medium)
                        .fill(CloveColors.card)
                        .overlay(
                            RoundedRectangle(cornerRadius: CloveCorners.medium)
                                .stroke(Theme.shared.accent.opacity(0.2), lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(mode == .cloveBackup ? "Choose Clove backup" : "Choose CSV file")
            .accessibilityHint(mode == .cloveBackup ? "Opens the file picker to select a Clove backup" : "Opens the file picker to select an older Clove CSV file")
        }
    }

    private var selectedFileSection: some View {
        VStack(alignment: .leading, spacing: CloveSpacing.medium) {
            Text("Selected file")
                .font(.headline)
                .foregroundStyle(CloveColors.primaryText)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: CloveSpacing.medium) {
                    selectedFileDetails
                    Spacer(minLength: 8)
                    changeFileButton
                }
                VStack(alignment: .leading, spacing: CloveSpacing.small) {
                    selectedFileDetails
                    changeFileButton
                }
            }
            .padding(CloveSpacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: CloveCorners.medium)
                    .fill(CloveColors.green.opacity(0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: CloveCorners.medium)
                            .stroke(CloveColors.green.opacity(0.3), lineWidth: 1)
                    )
            )
        }
    }

    private var selectedFileDetails: some View {
        HStack(spacing: CloveSpacing.medium) {
            Image(systemName: "doc.text.fill")
                .font(.title3)
                .foregroundStyle(CloveColors.green)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(selectedFileName)
                    .font(.body.weight(.medium))
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Text(mode == .cloveBackup ? "Clove backup ready to restore" : "CSV file ready to restore")
                    .font(.subheadline)
                    .foregroundStyle(CloveColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var changeFileButton: some View {
        Button("Change") {
            clearSelection()
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.shared.accent)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel("Change selected file")
    }

    private var confirmationSection: some View {
        VStack(alignment: .leading, spacing: CloveSpacing.medium) {
            HStack(alignment: .firstTextBaseline, spacing: CloveSpacing.small) {
                Image(systemName: mode == .cloveBackup ? "checkmark.shield" : "info.circle.fill")
                    .font(.body)
                    .foregroundStyle(Theme.shared.accent)
                    .accessibilityHidden(true)

                Text(mode == .cloveBackup ? "Ready to restore?" : "Before you restore from CSV")
                    .font(.headline)
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(confirmationMessage)
                .font(.subheadline)
                .foregroundStyle(CloveColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if mode == .legacyCSV {
                Text("If you have a Clove backup, we recommend using Restore from a backup instead so nothing is left out.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: CloveSpacing.medium) {
                    confirmCancelButton
                    confirmProceedButton
                }
                VStack(spacing: CloveSpacing.small) {
                    confirmProceedButton
                    confirmCancelButton
                }
            }
        }
        .padding(CloveSpacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CloveCorners.medium)
                .fill(CloveColors.card)
                .overlay(
                    RoundedRectangle(cornerRadius: CloveCorners.medium)
                        .stroke(Theme.shared.accent.opacity(0.35), lineWidth: 1)
                )
        )
    }

    private var confirmationMessage: String {
        switch mode {
        case .cloveBackup:
            return "Restoring this Clove backup will replace your current data and settings. Clove will save and verify a full recovery backup first."
        case .legacyCSV:
            return "CSV exports can't restore sleep, cycle data, custom metrics, medication history, reminders, or app settings. Restoring replaces your existing daily logs, meals, activities, and bowel movements. Clove will save and verify a full Clove backup of your current data first."
        }
    }

    private var confirmCancelButton: some View {
        Button {
            clearSelection()
        } label: {
            Text("Cancel")
                .font(.body.weight(.medium))
                .foregroundStyle(CloveColors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: CloveCorners.medium)
                        .fill(CloveColors.background)
                        .overlay(
                            RoundedRectangle(cornerRadius: CloveCorners.medium)
                                .stroke(CloveColors.secondaryText.opacity(0.3), lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cancel restore")
    }

    private var confirmProceedButton: some View {
        Button {
            if let fileURL = selectedFileURL {
                startImport(fileURL: fileURL)
            }
        } label: {
            Text(mode == .cloveBackup ? "Restore backup" : "Restore CSV")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: CloveCorners.medium)
                        .fill(Theme.shared.accent)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode == .cloveBackup ? "Restore backup" : "Restore CSV")
        .accessibilityHint("Creates a recovery backup first, then restores the selected file")
    }

    private var importProgressSection: some View {
        VStack(spacing: CloveSpacing.large) {
            Text(mode == .cloveBackup ? "Restoring your backup" : "Restoring your CSV")
                .font(.headline)
                .foregroundStyle(CloveColors.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: CloveSpacing.medium) {
                ProgressView(value: importProgress)
                    .progressViewStyle(LinearProgressViewStyle(tint: Theme.shared.accent))

                Text("\(Int(importProgress * 100))% Complete")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CloveColors.secondaryText)
            }

            Text("Please keep Clove open while restoring...")
                .font(.subheadline)
                .foregroundStyle(CloveColors.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(CloveSpacing.large)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: CloveCorners.large)
                .fill(CloveColors.card)
        )
    }

    private var backupInProgressBanner: some View {
        HStack(spacing: CloveSpacing.small) {
            ProgressView()
                .accessibilityHidden(true)
            Text("Creating your Clove backup...")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CloveColors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(CloveSpacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CloveCorners.medium)
                .fill(CloveColors.card)
        )
        .accessibilityElement(children: .combine)
    }

    private var importResultSection: some View {
        VStack(alignment: .leading, spacing: CloveSpacing.medium) {
            HStack(alignment: .firstTextBaseline, spacing: CloveSpacing.small) {
                Image(systemName: importSucceeded ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(importSucceeded ? CloveColors.success : CloveColors.error)
                    .accessibilityHidden(true)

                Text(importSucceeded ? "Restore complete" : "Restore failed")
                    .font(.headline)
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(resultMessage)
                .font(.subheadline)
                .foregroundStyle(CloveColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if let unrecognizedMessage = importResult?.columnSummary.unrecognizedColumnsMessage {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Columns not imported")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CloveColors.primaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(unrecognizedMessage)
                        .font(.subheadline)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(CloveSpacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: CloveCorners.small)
                        .fill(CloveColors.card)
                )
                .accessibilityElement(children: .combine)
            }

            if importSucceeded, let recoveryCheckpointURL {
                ShareLink(item: recoveryCheckpointURL) {
                    Label("Save recovery backup", systemImage: "lifepreserver")
                        .font(.body.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(Theme.shared.accent)
                .accessibilityHint("Saves the Clove backup created before this restore")
            }

            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(
                        RoundedRectangle(cornerRadius: CloveCorners.medium)
                            .fill(Theme.shared.accent)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(CloveSpacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CloveCorners.medium)
                .fill((importSucceeded ? CloveColors.success : CloveColors.error).opacity(0.1))
                .overlay(
                    RoundedRectangle(cornerRadius: CloveCorners.medium)
                        .stroke((importSucceeded ? CloveColors.success : CloveColors.error).opacity(0.3), lineWidth: 1)
                )
        )
    }

    private var actionBar: some View {
        VStack(spacing: 0) {
            Divider()

            ViewThatFits(in: .horizontal) {
                HStack(spacing: CloveSpacing.medium) {
                    backUpFirstButton
                    selectFileActionButton
                }
                VStack(spacing: CloveSpacing.small) {
                    selectFileActionButton
                    backUpFirstButton
                }
            }
            .padding(CloveSpacing.medium)
        }
        .background(CloveColors.card)
    }

    private var backUpFirstButton: some View {
        Button {
            backupFlow.startBackup()
        } label: {
            HStack(spacing: CloveSpacing.small) {
                if backupFlow.isCreatingBackup {
                    ProgressView()
                }
                Text(backupFlow.isCreatingBackup ? "Backing up..." : "Back up first")
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(CloveColors.primaryText)
            .padding(.vertical, 12)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: CloveCorners.medium)
                    .fill(CloveColors.background)
            )
        }
        .buttonStyle(.plain)
        .disabled(backupFlow.isCreatingBackup)
        .accessibilityLabel("Back up first")
        .accessibilityHint("Creates a full Clove backup of your current data before restoring")
    }

    private var selectFileActionButton: some View {
        Button {
            showFilePicker = true
        } label: {
            Text(mode == .cloveBackup ? "Choose backup" : "Choose CSV")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: CloveCorners.medium)
                        .fill(Theme.shared.accent)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helper Methods

    private func clearSelection() {
        selectedFileURL = nil
        selectedFileName = ""
        showConfirmation = false
    }

    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            selectedFileURL = url
            selectedFileName = url.lastPathComponent
            showConfirmation = true

        case .failure:
            nudgeState.beginImport()
            nudgeState.recordOutcome(source: mode, succeeded: false)
            importError = ImportError.fileReadError
            importCompleted = true
        }
    }

    private func startImport(fileURL: URL) {
        isImporting = true
        importProgress = 0.0
        importResult = nil
        archiveResult = nil
        importError = nil
        archiveErrorMessage = nil
        recoveryCheckpointURL = nil
        nudgeState.beginImport()

        if mode == .cloveBackup {
            Task {
                do {
                    let result = try CloveArchiveManager.shared.restoreArchive(from: fileURL)
                    await MainActor.run {
                        isImporting = false
                        importProgress = 1
                        importCompleted = true
                        archiveResult = result
                        recoveryCheckpointURL = CloveArchiveManager.shared.latestRecoveryCheckpointURL
                        nudgeState.recordOutcome(source: .cloveBackup, succeeded: true)
                        ToastManager.shared.showToast(
                            message: "Clove backup restored",
                            color: CloveColors.success,
                            icon: Image(systemName: "checkmark.circle")
                        )
                    }
                } catch {
                    await MainActor.run {
                        isImporting = false
                        importCompleted = true
                        archiveErrorMessage = error.localizedDescription
                        nudgeState.recordOutcome(source: .cloveBackup, succeeded: false)
                    }
                }
            }
            return
        }

        importManager.importFromCSV(fileURL: fileURL) { result in
            DispatchQueue.main.async {
                self.isImporting = false
                self.importProgress = 1.0
                self.importCompleted = true

                switch result {
                case .success(let result):
                    self.importResult = result
                    self.recoveryCheckpointURL = importManager.recoveryCheckpointURL
                    self.nudgeState.recordOutcome(source: .legacyCSV, succeeded: true)
                    if self.nudgeState.isPresented {
                        AccessibilityNotification.Announcement(PostImportBackupNudgeState.message).post()
                    }
                    ToastManager.shared.showToast(
                        message: "CSV data restored",
                        color: CloveColors.success,
                        icon: Image(systemName: "checkmark.circle")
                    )

                case .failure(let error):
                    self.importError = error
                    self.nudgeState.recordOutcome(source: .legacyCSV, succeeded: false)
                }
            }
        }
    }

    private func triggerNudgeBackup() {
        let shouldBackup: Bool
        if reduceMotion {
            shouldBackup = nudgeState.chooseBackUpNow()
        } else {
            shouldBackup = withAnimation(.easeInOut(duration: 0.2)) {
                nudgeState.chooseBackUpNow()
            }
        }
        if shouldBackup {
            backupFlow.startBackup()
        }
    }

    private func dismissNudge() {
        if reduceMotion {
            nudgeState.dismissNotNow()
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                nudgeState.dismissNotNow()
            }
        }
    }

    private var resultMessage: String {
        if let result = archiveResult {
            return """
            Your Clove backup is restored.

            • \(result.dailyLogCount) daily logs restored
            • \(result.symptomCount) symptoms restored
            • \(result.medicationCount) medications restored
            • \(result.reminderCount) reminders restored
            """
        } else if let result = importResult {
            var lines = [
                "• \(result.importedLogsCount) daily logs restored",
                "• \(result.createdSymptomsCount) symptoms added",
                "• \(result.createdBowelMovementsCount) bowel movements restored"
            ]
            if result.skippedRowsCount > 0 {
                lines.append("• \(result.skippedRowsCount) rows skipped")
            }
            return lines.joined(separator: "\n")
        } else if let error = importError {
            return error.localizedDescription + "\n\n" + (error.recoverySuggestion ?? "")
        } else if let archiveErrorMessage {
            return archiveErrorMessage
        } else {
            return "Restore completed"
        }
    }

    private var importSucceeded: Bool {
        importResult != nil || archiveResult != nil
    }
}

// MARK: - Post-Import Backup Nudge Card

struct PostImportBackupNudgeCard: View {
    let isCreatingBackup: Bool
    let onBackUpNow: () -> Void
    let onNotNow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CloveSpacing.medium) {
            HStack(alignment: .top, spacing: CloveSpacing.small) {
                Image(systemName: "externaldrive.badge.checkmark")
                    .font(.title3)
                    .foregroundStyle(Theme.shared.accent)
                    .accessibilityHidden(true)

                Text(PostImportBackupNudgeState.message)
                    .font(.body)
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: CloveSpacing.small) {
                    backUpNowButton
                    notNowButton
                }
                VStack(spacing: CloveSpacing.small) {
                    backUpNowButton
                    notNowButton
                }
            }
        }
        .padding(CloveSpacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CloveCorners.medium)
                .fill(CloveColors.card)
                .overlay(
                    RoundedRectangle(cornerRadius: CloveCorners.medium)
                        .stroke(Theme.shared.accent.opacity(0.4), lineWidth: 1.5)
                )
        )
        .accessibilityElement(children: .contain)
    }

    private var backUpNowButton: some View {
        Button(action: onBackUpNow) {
            HStack(spacing: CloveSpacing.small) {
                if isCreatingBackup {
                    ProgressView()
                        .tint(.white)
                }
                Text(PostImportBackupNudgeState.backUpNowTitle)
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: CloveCorners.medium)
                    .fill(Theme.shared.accent)
            )
        }
        .buttonStyle(.plain)
        .disabled(isCreatingBackup)
        .accessibilityLabel(PostImportBackupNudgeState.backUpNowTitle)
        .accessibilityHint("Creates a full Clove backup you can save to Files or iCloud Drive")
    }

    private var notNowButton: some View {
        Button(action: onNotNow) {
            Text(PostImportBackupNudgeState.notNowTitle)
                .font(.body.weight(.medium))
                .foregroundStyle(CloveColors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: CloveCorners.medium)
                        .fill(CloveColors.background)
                        .overlay(
                            RoundedRectangle(cornerRadius: CloveCorners.medium)
                                .stroke(CloveColors.secondaryText.opacity(0.35), lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PostImportBackupNudgeState.notNowTitle)
        .accessibilityHint("Dismisses this backup reminder")
    }
}

// MARK: - How It Works Step Component

struct HowItWorksStep: View {
    let number: Int
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: CloveSpacing.medium) {
            ZStack {
                Circle()
                    .fill(Theme.shared.accent)
                    .frame(width: 28, height: 28)

                Text("\(number)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(CloveColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number): \(title). \(description)")
    }
}

#Preview("Restore from a backup") {
    NavigationStack {
        DataImportView(mode: .cloveBackup)
    }
}

#Preview("Restore from an older CSV export") {
    NavigationStack {
        DataImportView(mode: .legacyCSV)
    }
}
