import Foundation

/// Seam for stopped medications.
///
/// A parallel change adds `TrackedMedication.isActive` plus repository stop/resume
/// methods. This file is the only integration point. Do not add a migration here
/// and do not edit `MedicationRepository`.
///
/// After that change is on this branch:
/// 1. Rebase onto it.
/// 2. Update `CurrentMedicationActivityStatus` so `resumeIsAvailable` is true,
///    `stoppedMedications()` returns medications with `isActive == false`, and
///    `resumeMedication(id:)` sets that medication active again.
/// 3. Leave history rows in place. Resume must not delete them.
protocol MedicationActivityStatus {
    /// False while the isActive column and resume API are not in this build.
    var resumeIsAvailable: Bool { get }
    func stoppedMedications() -> [TrackedMedication]
    func resumeMedication(id: Int64) -> Bool
}

/// Stub used until the isActive work is merged. It does not read or write the database.
struct CurrentMedicationActivityStatus: MedicationActivityStatus {
    var resumeIsAvailable: Bool { false }

    func stoppedMedications() -> [TrackedMedication] { [] }

    func resumeMedication(id: Int64) -> Bool { false }
}

enum MedicationResumeOutcome: Equatable {
    case resumed
    case unavailable
    case failed
    case missingIdentifier
}

enum MedicationResume {
    static func perform(id: Int64?, using status: any MedicationActivityStatus) -> MedicationResumeOutcome {
        guard let id else { return .missingIdentifier }
        guard status.resumeIsAvailable else { return .unavailable }
        return status.resumeMedication(id: id) ? .resumed : .failed
    }
}
