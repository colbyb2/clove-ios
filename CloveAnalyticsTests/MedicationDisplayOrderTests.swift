import XCTest
@testable import Clove

final class MedicationDisplayOrderTests: XCTestCase {
    func testSavedOrderComesFirstAndUnknownMedicationsKeepTheirOrder() {
        let medications = [
            medication(id: 1, name: "Alpha"),
            medication(id: 2, name: "Beta"),
            medication(id: 3, name: "Gamma")
        ]

        let sorted = MedicationDisplayOrder.sorted(medications, by: [3, 1])

        XCTAssertEqual(sorted.map(\.id), [3, 1, 2])
    }

    func testEmptyOrderLeavesTheLoadedListAlone() {
        let medications = [
            medication(id: 2, name: "Beta"),
            medication(id: 1, name: "Alpha")
        ]

        XCTAssertEqual(MedicationDisplayOrder.sorted(medications, by: []).map(\.id), [2, 1])
    }

    func testOrderRoundTripsThroughUserDefaults() throws {
        let suiteName = "MedicationDisplayOrderTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        MedicationDisplayOrder.save([9, 4, 4], defaults: defaults)

        XCTAssertEqual(MedicationDisplayOrder.savedIDs(defaults: defaults), [9, 4, 4])
    }

    private func medication(id: Int64, name: String) -> TrackedMedication {
        var medication = TrackedMedication(name: name)
        medication.id = id
        return medication
    }
}
