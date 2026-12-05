import XCTest
@testable import Clove

final class SettingsSearchTests: XCTestCase {
    func testRootOrderMatchesTheTwoLevelTree() {
        XCTAssertEqual(
            SettingsCatalog.rootEntries.map(\.title),
            [
                "Medications",
                "Arrange Today",
                "Tracking",
                "Reminders",
                "Insights",
                "Your data",
                "Appearance",
                "Privacy & About"
            ]
        )
        XCTAssertEqual(SettingsCatalog.rootEntries.map(\.id), SettingsCatalog.rootOrder)
        XCTAssertTrue(SettingsCatalog.rootEntries.allSatisfy { $0.navigationPath.count == 1 })
    }

    func testHelpAndDocsRowIsSearchable() {
        for term in ["help", "docs", "guide", "how to"] {
            assertIncludes(term, title: "Help & Docs")
        }
        XCTAssertEqual(CloveLinks.docsURL.absoluteString, "https://clove.gloaming.software/docs/index.html")
    }

    func testTitleSynonymsCaseAndDiacritics() {
        assertIncludes("medications", title: "Medications")
        assertIncludes("MEDICATIONS", title: "Medications")
        assertIncludes("  Médications  ", title: "Medications")
        assertIncludes("meds", title: "Medications")
        assertIncludes("pills", title: "Medications")
        assertIncludes("PRN", title: "Medications")
        assertIncludes("dose", title: "Medications")
        assertIncludes("prescriptions", title: "Medications")
        assertIncludes("medicines", title: "Medications")

        assertIncludes("period", title: "Cycle")
        assertIncludes("flow", title: "Cycle")

        assertIncludes("backup", title: "Your data")
        assertIncludes("backup", title: "Back up your data")
        assertIncludes("backup", title: "Restore from a backup")
        assertIncludes("CSV", title: "Your data")
        assertIncludes("CSV", title: "Restore from a backup")
        assertIncludes("CSV", title: "Export as spreadsheet (CSV)")
        assertIncludes("CSV", title: "Restore from an older CSV export")
        assertIncludes("json", title: "Your data")
        assertIncludes("export", title: "Your data")
        assertIncludes("export", title: "Export as spreadsheet (CSV)")
        assertIncludes("import", title: "Your data")
        assertIncludes("import", title: "Restore from a backup")
        assertIncludes("import", title: "Restore from an older CSV export")

        assertIncludes("focus", title: "Focused check-in")
        assertIncludes("reorder", title: "Arrange Today")
        XCTAssertEqual(results(for: "focus").first?.navigationPath ?? [], [.arrangeToday])
        XCTAssertEqual(results(for: "reorder").first?.navigationPath ?? [], [.arrangeToday])

        assertIncludes("notifications", title: "Reminders")
        assertIncludes("alarm", title: "Reminders")
        assertIncludes("water", title: "Hydration")
        assertIncludes("drinks", title: "Hydration")
        assertIncludes("HYDRATION", title: "Hydration")
        assertIncludes("statistics", title: "Insights")
        assertIncludes("dark mode", title: "Appearance")
        assertIncludes("theme", title: "Appearance")
    }

    func testSearchMatchesWordPrefixesRatherThanSubstrings() {
        XCTAssertFalse(
            results(for: "as").contains { $0.id == "medications" || $0.title == "Medications" },
            "as matched \(results(for: "as").map(\.title))"
        )
        assertIncludes("save", title: "Your data")
        XCTAssertFalse(
            results(for: "save").contains { $0.id == "automaticSaving" },
            "save matched \(results(for: "save").map(\.title))"
        )
    }

    func testStoppedMedicationsStayOutOfSearchWhenNoneAreStopped() {
        let stopped = SettingsSearch.results(for: "stopped", includeStoppedMedications: false)
        let resume = SettingsSearch.results(for: "resume", includeStoppedMedications: false)
        XCTAssertFalse(stopped.contains { $0.id == SettingsSearch.stoppedMedicationsEntryID })
        XCTAssertFalse(resume.contains { $0.id == SettingsSearch.stoppedMedicationsEntryID })

        let visible = SettingsSearch.results(for: "stopped", includeStoppedMedications: true)
        XCTAssertTrue(visible.contains { $0.id == SettingsSearch.stoppedMedicationsEntryID })
    }

    func testStoppedListFollowsIsActiveAndResumeRestoresTracking() throws {
        let database = try TestDatabaseManager()
        let repository = MedicationRepository(
            databaseManager: database,
            analyticsRevisionSource: TestRevisionSource()
        )
        let activeID = try XCTUnwrap(repository.insertMedicationWithHistory(
            TrackedMedication(name: "Lisinopril", dosage: "10 mg"),
            changeType: "added",
            newValue: "Lisinopril"
        ))
        let stoppedID = try XCTUnwrap(repository.insertMedicationWithHistory(
            TrackedMedication(name: "Ibuprofen", dosage: "200 mg"),
            changeType: "added",
            newValue: "Ibuprofen"
        ))
        XCTAssertTrue(repository.stopTracking(id: stoppedID))

        let status = CurrentMedicationActivityStatus(repository: repository)
        let stopped = status.stoppedMedications()
        XCTAssertEqual(stopped.map(\.id), [stoppedID])
        XCTAssertTrue(stopped.allSatisfy { !$0.isActive })
        XCTAssertFalse(stopped.contains { $0.id == activeID })

        let shown = SettingsSearch.results(
            for: "stopped",
            includeStoppedMedications: !status.stoppedMedications().isEmpty
        )
        XCTAssertTrue(shown.contains { $0.id == SettingsSearch.stoppedMedicationsEntryID })

        XCTAssertEqual(MedicationResume.perform(id: stoppedID, using: status), .resumed)
        XCTAssertTrue(status.stoppedMedications().isEmpty)
        XCTAssertEqual(repository.getMedication(id: stoppedID)?.isActive, true)
        XCTAssertEqual(repository.getMedication(id: stoppedID)?.dosage, "200 mg")
        XCTAssertTrue(repository.getTrackedMedications().contains { $0.id == stoppedID })
        XCTAssertEqual(
            Set(repository.getMedicationHistory(for: stoppedID).map(\.changeType)),
            ["added", "stopped", "resumed"]
        )

        let emptySearch = SettingsSearch.results(
            for: "resume",
            includeStoppedMedications: !status.stoppedMedications().isEmpty
        )
        XCTAssertFalse(emptySearch.contains { $0.id == SettingsSearch.stoppedMedicationsEntryID })
    }

    func testArrangeOrderPersistsThroughSortOrder() throws {
        let database = try TestDatabaseManager()
        let repository = MedicationRepository(
            databaseManager: database,
            analyticsRevisionSource: TestRevisionSource()
        )
        let first = try XCTUnwrap(repository.insertMedicationWithHistory(
            TrackedMedication(name: "Alpha"),
            changeType: "added",
            newValue: "Alpha"
        ))
        let second = try XCTUnwrap(repository.insertMedicationWithHistory(
            TrackedMedication(name: "Beta"),
            changeType: "added",
            newValue: "Beta"
        ))

        try repository.reorderMedications([second, first])

        let reloaded = MedicationRepository(
            databaseManager: database,
            analyticsRevisionSource: TestRevisionSource()
        )
        let ordered = try reloaded.loadTrackedMedications()
        XCTAssertEqual(ordered.map(\.id), [second, first])
        XCTAssertEqual(ordered.map(\.sortOrder), [0, 1])
    }

    func testTitleMatchesRankAheadOfKeywordMatches() {
        let titles = results(for: "theme").map(\.title)
        XCTAssertEqual(titles.first, "Theme")
        XCTAssertTrue(titles.contains("Appearance"))
    }

    func testNoResultsAndBlankQueries() {
        XCTAssertTrue(results(for: "zzzz-not-a-setting").isEmpty)
        XCTAssertTrue(results(for: "   ").isEmpty)
        XCTAssertTrue(results(for: "").isEmpty)
        XCTAssertGreaterThanOrEqual(SettingsCatalog.commonDestinations.count, 4)
        for entry in SettingsCatalog.commonDestinations {
            XCTAssertEqual(SettingsCatalog.entry(id: entry.id)?.id, entry.id)
            XCTAssertLessThanOrEqual(entry.navigationPath.count, 2)
        }
    }

    func testEveryCatalogEntryResolvesToADestination() {
        var ids = Set<String>()
        for entry in SettingsCatalog.entries {
            XCTAssertTrue(ids.insert(entry.id).inserted, "Duplicate catalog id \(entry.id)")
            XCTAssertFalse(entry.title.isEmpty, entry.id)
            XCTAssertFalse(entry.navigationPath.isEmpty, entry.id)
            XCTAssertLessThanOrEqual(entry.navigationPath.count, 2, entry.id)
            for route in entry.navigationPath {
                XCTAssertFalse(SettingsDestinations.label(for: route).isEmpty, "\(entry.id) \(route)")
            }
            let destination = entry.navigationPath[entry.navigationPath.count - 1]
            XCTAssertTrue(
                destination.highlightAnchors.contains(entry.highlight),
                "\(entry.id) highlights \(entry.highlight) which \(destination) does not show"
            )
        }

        let reachable = Set(SettingsCatalog.entries.flatMap(\.navigationPath))
        for route in SettingsRoute.allCases {
            XCTAssertTrue(reachable.contains(route), "\(route) is missing from the settings catalog")
            XCTAssertFalse(SettingsDestinations.label(for: route).isEmpty)
            XCTAssertTrue(route.highlightAnchors.contains(route.primaryAnchor))
        }
    }

    func testGroupedResultsKeepSectionOrder() {
        let groups = SettingsSearch.grouped(results(for: "csv"))
        let indexes = groups.map(\.section.sortIndex)
        XCTAssertEqual(indexes, indexes.sorted())
        XCTAssertTrue(groups.contains { $0.section == .yourData })
    }

    func testResumeReportsOutcomeWithoutDroppingHistory() {
        let spy = SpyMedicationActivityStatus(resumeIsAvailable: false, stopped: [], resumeResult: true)
        XCTAssertEqual(MedicationResume.perform(id: 4, using: spy), .unavailable)
        XCTAssertTrue(spy.resumedIDs.isEmpty)

        spy.resumeIsAvailable = true
        XCTAssertEqual(MedicationResume.perform(id: 4, using: spy), .resumed)
        XCTAssertEqual(spy.resumedIDs, [4])

        spy.resumeResult = false
        XCTAssertEqual(MedicationResume.perform(id: 9, using: spy), .failed)
        XCTAssertEqual(MedicationResume.perform(id: nil, using: spy), .missingIdentifier)
        XCTAssertEqual(spy.resumedIDs, [4, 9])
    }

    private func results(for query: String) -> [SettingsCatalogEntry] {
        SettingsSearch.results(for: query)
    }

    private func assertIncludes(
        _ query: String,
        title: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            results(for: query).contains { $0.title == title },
            "\(query) matched \(results(for: query).map(\.title))",
            file: file,
            line: line
        )
    }
}

private final class SpyMedicationActivityStatus: MedicationActivityStatus {
    var resumeIsAvailable: Bool
    var stopped: [TrackedMedication]
    var resumeResult: Bool
    private(set) var resumedIDs: [Int64] = []

    init(resumeIsAvailable: Bool, stopped: [TrackedMedication], resumeResult: Bool) {
        self.resumeIsAvailable = resumeIsAvailable
        self.stopped = stopped
        self.resumeResult = resumeResult
    }

    func stoppedMedications() -> [TrackedMedication] { stopped }

    func resumeMedication(id: Int64) -> Bool {
        resumedIDs.append(id)
        return resumeResult
    }
}
