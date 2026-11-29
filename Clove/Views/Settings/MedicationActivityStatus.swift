import Foundation

/// Settings reads stopped medications through the repository that owns `isActive`.
/// Resume calls `resumeTracking`, which turns the medication back on and keeps its history.
protocol MedicationActivityStatus {
    var resumeIsAvailable: Bool { get }
    func activeMedications() -> [TrackedMedication]
    func stoppedMedications() -> [TrackedMedication]
    func resumeMedication(id: Int64) -> Bool
}

extension MedicationActivityStatus {
    func activeMedications() -> [TrackedMedication] { [] }
}

struct CurrentMedicationActivityStatus: MedicationActivityStatus {
    var resumeIsAvailable: Bool { true }

    private let repository: MedicationRepository

    init(repository: MedicationRepository = .shared) {
        self.repository = repository
    }

    func activeMedications() -> [TrackedMedication] {
        repository.getTrackedMedications()
    }

    func stoppedMedications() -> [TrackedMedication] {
        repository.getStoppedMedications().filter { !$0.isActive }
    }

    func resumeMedication(id: Int64) -> Bool {
        repository.resumeTracking(id: id)
    }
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
