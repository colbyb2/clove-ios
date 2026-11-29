import Foundation

// Temporary until PR #5.
//
// PR #5 adds a real `sortOrder` column and `loadTrackedMedications()` /
// `reorderMedications(_:)` on MedicationRepository, with these same signatures.
// This file only exists so the branch builds before that lands. It stores the
// arranged id list in UserDefaults, which is not included in backups.
// When rebasing onto #5, delete this file and `MedicationDisplayOrderTests`.

/// On-device display order for tracked medications.
///
/// `ArrangeMedicationsView` calls `loadTrackedMedications()` and
/// `reorderMedications(_:)`. The medication table has no order column, and this
/// change does not add one. The arranged id list is kept in `UserDefaults` and
/// applied when that screen reloads.
enum MedicationDisplayOrder {
    static let storageKey = "clove.trackedMedication.displayOrder"

    static func savedIDs(defaults: UserDefaults = .standard) -> [Int64] {
        (defaults.stringArray(forKey: storageKey) ?? []).compactMap(Int64.init)
    }

    static func save(_ ids: [Int64], defaults: UserDefaults = .standard) {
        defaults.set(ids.map(String.init), forKey: storageKey)
    }

    /// Medications named in `ids` come first, in that order. Everything else keeps its relative order.
    static func sorted(_ medications: [TrackedMedication], by ids: [Int64]) -> [TrackedMedication] {
        guard !ids.isEmpty else { return medications }
        var rank: [Int64: Int] = [:]
        for (index, id) in ids.enumerated() where rank[id] == nil {
            rank[id] = index
        }
        return medications.enumerated().sorted { lhs, rhs in
            let left = lhs.element.id.flatMap { rank[$0] } ?? Int.max
            let right = rhs.element.id.flatMap { rank[$0] } ?? Int.max
            if left != right { return left < right }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}

enum MedicationOrderError: LocalizedError {
    case couldNotStoreOrder

    var errorDescription: String? {
        switch self {
        case .couldNotStoreOrder:
            "The new medication order couldn't be saved."
        }
    }
}

extension MedicationRepository {
    /// Medications in the saved arrange order. Declared `throws` so the arrange screen can surface a failure.
    func loadTrackedMedications() throws -> [TrackedMedication] {
        MedicationDisplayOrder.sorted(
            getTrackedMedications(),
            by: MedicationDisplayOrder.savedIDs()
        )
    }

    /// Remembers `ids` as the arrange order. The next `loadTrackedMedications()` uses it.
    func reorderMedications(_ ids: [Int64]) throws {
        let defaults = UserDefaults.standard
        MedicationDisplayOrder.save(ids, defaults: defaults)
        guard MedicationDisplayOrder.savedIDs(defaults: defaults) == ids else {
            throw MedicationOrderError.couldNotStoreOrder
        }
    }
}
