import Foundation
import GRDB

struct TrackedMedication: Codable, FetchableRecord, PersistableRecord, Identifiable {
    var id: Int64?
    var name: String
    var dosage: String
    var instructions: String
    var isAsNeeded: Bool
    /// False when the person has stopped tracking. Missing values (older backups
    /// and databases mid-upgrade) mean the medication is still active.
    var isActive: Bool = true
    /// Display order on Today. Missing values keep the previous order, which is by id.
    var sortOrder: Int = 0

    init(
        name: String,
        dosage: String = "",
        instructions: String = "",
        isAsNeeded: Bool = false,
        isActive: Bool = true,
        sortOrder: Int = 0
    ) {
        self.name = name
        self.dosage = dosage
        self.instructions = instructions
        self.isAsNeeded = isAsNeeded
        self.isActive = isActive
        self.sortOrder = sortOrder
    }

    var normalizedName: String {
        Self.normalizedName(name)
    }

    static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func hasSameName(as other: String) -> Bool {
        normalizedName == Self.normalizedName(other)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, dosage, instructions, isAsNeeded, isActive, sortOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int64.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        dosage = try container.decodeIfPresent(String.self, forKey: .dosage) ?? ""
        instructions = try container.decodeIfPresent(String.self, forKey: .instructions) ?? ""
        isAsNeeded = try container.decodeIfPresent(Bool.self, forKey: .isAsNeeded) ?? false
        // Missing key: older backups, and rows decoded by migrations that ran
        // before this column existed. A thrown missing-key error means the same thing.
        do {
            isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        } catch {
            isActive = true
        }
        do {
            sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        } catch {
            sortOrder = 0
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(dosage, forKey: .dosage)
        try container.encode(instructions, forKey: .instructions)
        try container.encode(isAsNeeded, forKey: .isAsNeeded)
        // Omit the active default so existing v1/v2 backup checksums still match.
        // Stopped medications write `isActive: false`. Database updates that flip
        // the flag use SQL, because an omitted `true` would not change the column.
        if !isActive {
            try container.encode(isActive, forKey: .isActive)
        }
        // Omit the zero default so backups written before this column still checksum.
        if sortOrder != 0 {
            try container.encode(sortOrder, forKey: .sortOrder)
        }
    }
}
