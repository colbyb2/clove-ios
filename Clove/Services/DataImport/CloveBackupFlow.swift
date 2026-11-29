import Foundation
import SwiftUI

enum RestoreSource: Equatable, Hashable {
    case cloveBackup
    case legacyCSV
}

/// Exact copy for the Settings > "Your data" screen.
enum YourDataCopy {
    static let screenTitle = "Your data"

    static let backupSectionTitle = "Backup"
    static let backUpYourDataTitle = "Back up your data"
    static let restoreFromBackupTitle = "Restore from a backup"
    static let backupSectionFooter = "A Clove backup holds everything you've tracked and your settings. Keep it somewhere safe, like Files or iCloud Drive."

    static let exportSectionTitle = "Export"
    static let exportCSVTitle = "Export as spreadsheet (CSV)"
    static let exportSectionFooter = "A spreadsheet for you or your doctor. It isn't a full backup, so use Back up your data for that."

    static let legacyCSVRestoreTitle = "Restore from an older CSV export"
    static let legacyCSVRestoreFooter = "For CSV files from older versions of Clove."
}

/// Manages the one-time post-import backup nudge shown after a successful legacy CSV restore.
struct PostImportBackupNudgeState: Equatable {
    static let message = "Your data is restored. To keep it safe going forward, make a Clove backup now."
    static let backUpNowTitle = "Back up now"
    static let notNowTitle = "Not now"

    private(set) var isPresented = false
    private(set) var didTriggerBackupFlow = false
    private(set) var presentationCountForCurrentImport = 0

    mutating func beginImport() {
        isPresented = false
        didTriggerBackupFlow = false
        presentationCountForCurrentImport = 0
    }

    mutating func recordOutcome(source: RestoreSource, succeeded: Bool) {
        guard source == .legacyCSV, succeeded else {
            isPresented = false
            return
        }
        guard presentationCountForCurrentImport == 0 else {
            return
        }
        presentationCountForCurrentImport = 1
        isPresented = true
    }

    mutating func dismissNotNow() {
        isPresented = false
    }

    /// Dismisses the nudge and returns `true` when the caller should open the normal backup flow.
    @discardableResult
    mutating func chooseBackUpNow() -> Bool {
        guard isPresented else { return false }
        isPresented = false
        didTriggerBackupFlow = true
        return true
    }
}

/// Summarizes how CSV headers were classified during a legacy CSV import.
struct CSVImportColumnSummary: Equatable {
    let importedStandardColumns: [String]
    let symptomColumns: [String]
    let unrecognizedColumns: [String]

    static let empty = CSVImportColumnSummary(
        importedStandardColumns: [],
        symptomColumns: [],
        unrecognizedColumns: []
    )

    var hasUnrecognizedColumns: Bool {
        !unrecognizedColumns.isEmpty
    }

    var unrecognizedColumnsMessage: String? {
        guard !unrecognizedColumns.isEmpty else { return nil }
        let names = unrecognizedColumns.joined(separator: ", ")
        if unrecognizedColumns.count == 1 {
            return "1 column wasn't recognized and wasn't imported: \(names)."
        }
        return "\(unrecognizedColumns.count) columns weren't recognized and weren't imported: \(names)."
    }

    static func classify(
        headers: [String],
        rows: [[String]],
        existingSymptomNames: Set<String> = []
    ) -> CSVImportColumnSummary {
        var importedStandard: [String] = []
        var importedStandardSeen: Set<String> = []
        var symptoms: [String] = []
        var symptomsSeen: Set<String> = []
        var unrecognized: [String] = []
        var unrecognizedSeen: Set<String> = []

        for (index, rawHeader) in headers.enumerated() {
            let header = rawHeader.trimmingCharacters(in: .whitespacesAndNewlines)

            if ImportValidator.supportedStandardColumns.contains(header) {
                if importedStandardSeen.insert(header).inserted {
                    importedStandard.append(header)
                }
                continue
            }

            if ImportValidator.backupOnlyColumns.contains(header) {
                continue
            }

            let nonEmptyValues: [String] = rows.compactMap { row in
                guard index < row.count else { return nil }
                let trimmed = row[index].trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }

            if header.isEmpty {
                if !nonEmptyValues.isEmpty {
                    let placeholder = "(unnamed column)"
                    if unrecognizedSeen.insert(placeholder).inserted {
                        unrecognized.append(placeholder)
                    }
                }
                continue
            }

            let allValidSymptomRatings = !nonEmptyValues.isEmpty && nonEmptyValues.allSatisfy { value in
                guard let rating = Int(value) else { return false }
                return (0...10).contains(rating)
            }

            if allValidSymptomRatings || (nonEmptyValues.isEmpty && existingSymptomNames.contains(header)) {
                if symptomsSeen.insert(header).inserted {
                    symptoms.append(header)
                }
            } else {
                if unrecognizedSeen.insert(header).inserted {
                    unrecognized.append(header)
                }
            }
        }

        return CSVImportColumnSummary(
            importedStandardColumns: importedStandard,
            symptomColumns: symptoms,
            unrecognizedColumns: unrecognized
        )
    }
}

/// Runs Clove's standard backup flow (creating a Clove backup file and presenting the share sheet).
@Observable
@MainActor
final class CloveBackupFlow {
    var isCreatingBackup = false
    var backupFileURL: URL?
    var showShareSheet = false
    var errorMessage: String?
    var showErrorAlert = false

    private let createArchive: @Sendable () throws -> URL

    init(createArchive: @escaping @Sendable () throws -> URL = { try CloveArchiveManager.shared.createArchiveFile() }) {
        self.createArchive = createArchive
    }

    func startBackup() {
        guard !isCreatingBackup else { return }
        isCreatingBackup = true
        let create = createArchive

        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try create()
                }.value
                self.isCreatingBackup = false
                self.backupFileURL = url
                self.showShareSheet = true
                ToastManager.shared.showToast(
                    message: "Clove backup created",
                    color: CloveColors.success,
                    icon: Image(systemName: "checkmark.circle")
                )
            } catch {
                self.isCreatingBackup = false
                self.errorMessage = error.localizedDescription
                self.showErrorAlert = true
            }
        }
    }
}

private struct CloveBackupPresentationModifier: ViewModifier {
    @Bindable var flow: CloveBackupFlow

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $flow.showShareSheet) {
                if let url = flow.backupFileURL {
                    ShareSheet(items: [url])
                }
            }
            .alert("Backup Failed", isPresented: $flow.showErrorAlert) {
                Button("OK") {}
            } message: {
                Text(flow.errorMessage ?? "Clove couldn't create a backup.")
            }
    }
}

extension View {
    func cloveBackupPresentation(_ flow: CloveBackupFlow) -> some View {
        modifier(CloveBackupPresentationModifier(flow: flow))
    }
}
