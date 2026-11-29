import Foundation

struct MedicationAdherence: Codable, Equatable {
    /// Sentinel id for a medication logged on one day and not on the tracked list.
    static let oneTimeMedicationID: Int64 = -1

    var medicationId: Int64
    var medicationName: String
    var wasTaken: Bool
    var isAsNeeded: Bool
    var notes: String?
    /// Optional dose captured with a just-today entry so it can become a tracked medication later.
    var dosage: String?

    var isJustToday: Bool { medicationId == Self.oneTimeMedicationID }

    func hasSameName(as other: String) -> Bool {
        TrackedMedication.normalizedName(medicationName) == TrackedMedication.normalizedName(other)
    }

    init(
        medicationId: Int64,
        medicationName: String,
        wasTaken: Bool = false,
        isAsNeeded: Bool = false,
        notes: String? = nil,
        dosage: String? = nil
    ) {
        self.medicationId = medicationId
        self.medicationName = medicationName
        self.wasTaken = wasTaken
        self.isAsNeeded = isAsNeeded
        self.notes = notes
        let trimmedDosage = dosage?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.dosage = (trimmedDosage?.isEmpty == false) ? trimmedDosage : nil
    }
}
