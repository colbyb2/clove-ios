import XCTest
@testable import Clove

final class TipNavigationTests: XCTestCase {
    func testAppTabKeepsTheOriginalTabOrder() {
        XCTAssertEqual(AppTab.allCases, [.today, .insights, .history, .search, .settings])
        XCTAssertEqual(AppTab.allCases.map(\.rawValue), [0, 1, 2, 3, 4])

        let coordinator = NavigationCoordinator()
        coordinator.selectedTab = .search
        coordinator.editDayInTodayView(date: Date())
        XCTAssertEqual(coordinator.selectedTab, .today)
    }

    func testEveryDestinationOpensTheRightTab() {
        let expected: [TipDestination: AppTab] = [
            .history: .history,
            .search: .search,
            .insightsHypotheses: .insights,
            .todayNotes: .today,
            .todayFlare: .today,
            .settingsSearch: .settings,
            .settings(entryID: TipSettingsEntryID.theme): .settings
        ]
        for (destination, tab) in expected {
            let coordinator = NavigationCoordinator()
            coordinator.open(destination)
            XCTAssertEqual(coordinator.selectedTab, tab, "\(destination)")
            XCTAssertEqual(destination.tab, tab, "\(destination)")
        }

        for destination in TipDestination.allKnown {
            let coordinator = NavigationCoordinator()
            coordinator.selectedTab = destination.tab == .today ? .history : .today
            coordinator.open(destination)
            XCTAssertEqual(coordinator.selectedTab, destination.tab, "\(destination)")
        }
    }

    func testTabOnlyDestinationsLeaveNothingPending() {
        for destination in [TipDestination.history, .search] {
            let coordinator = NavigationCoordinator()
            coordinator.open(destination)
            XCTAssertNil(coordinator.pendingTipDestination, "\(destination)")
            XCTAssertTrue(coordinator.insightsPath.isEmpty)
            XCTAssertTrue(coordinator.settingsRouter.path.isEmpty)
        }
    }

    func testInsightsHypothesesPushesDiscoverThenHypotheses() {
        let coordinator = NavigationCoordinator()
        coordinator.open(.insightsHypotheses)
        XCTAssertEqual(coordinator.selectedTab, .insights)
        XCTAssertEqual(coordinator.insightsPath, [.discover, .hypotheses])
        XCTAssertNil(coordinator.pendingTipDestination)
    }

    func testTodayDestinationsHandOffToTodayView() {
        for destination in [TipDestination.todayNotes, .todayFlare] {
            let coordinator = NavigationCoordinator()
            coordinator.open(destination)
            XCTAssertEqual(coordinator.selectedTab, .today)
            XCTAssertEqual(coordinator.pendingTipDestination, destination)
            XCTAssertNil(coordinator.targetDate, "Tips should not change the day Today shows")
        }
    }

    func testSettingsSearchPopsToTheSearchableRoot() throws {
        let coordinator = NavigationCoordinator()
        coordinator.settingsRouter.show(try XCTUnwrap(SettingsCatalog.entry(id: "theme")))
        XCTAssertFalse(coordinator.settingsRouter.path.isEmpty)

        coordinator.open(.settingsSearch)
        XCTAssertEqual(coordinator.selectedTab, .settings)
        XCTAssertTrue(coordinator.settingsRouter.path.isEmpty)
        XCTAssertNil(coordinator.settingsRouter.highlight)
        XCTAssertEqual(coordinator.pendingTipDestination, .settingsSearch)
    }

    func testEveryTipSettingsEntryResolvesToARealCatalogEntry() throws {
        XCTAssertEqual(Set(TipSettingsEntryID.all).count, TipSettingsEntryID.all.count)
        for id in TipSettingsEntryID.all {
            let entry = try XCTUnwrap(SettingsCatalog.entry(id: id), "\(id) is not in the settings catalog")
            let destination = try XCTUnwrap(entry.navigationPath.last, id)
            XCTAssertTrue(destination.highlightAnchors.contains(entry.highlight), id)

            let coordinator = NavigationCoordinator()
            coordinator.open(.settings(entryID: id))
            XCTAssertEqual(coordinator.selectedTab, .settings, id)
            XCTAssertEqual(coordinator.settingsRouter.path, entry.navigationPath, id)
            XCTAssertEqual(coordinator.settingsRouter.highlight?.anchor, entry.highlight, id)
            XCTAssertEqual(coordinator.pendingTipDestination, .settings(entryID: id))
        }
    }

    func testTipSettingsEntriesLandOnTheExpectedScreens() throws {
        let expected: [(String, [SettingsRoute], SettingsAnchor)] = [
            (TipSettingsEntryID.theme, [.appearance, .theme], .theme),
            (TipSettingsEntryID.arrangeToday, [.arrangeToday], .arrangeToday),
            (TipSettingsEntryID.backup, [.yourData], .backupData),
            (TipSettingsEntryID.exportData, [.yourData, .exportData], .exportData),
            (TipSettingsEntryID.reminders, [.reminders], .reminders),
            (TipSettingsEntryID.manageMedications, [.medications, .manageMedications], .manageMedications),
            (TipSettingsEntryID.gentlePlans, [.tracking, .whatToTrack], .gentlePlans),
            (TipSettingsEntryID.yourData, [.yourData], .yourData),
            (TipSettingsEntryID.whatToTrack, [.tracking, .whatToTrack], .whatToTrack)
        ]
        XCTAssertEqual(expected.map(\.0), TipSettingsEntryID.all)
        for (id, path, anchor) in expected {
            let coordinator = NavigationCoordinator()
            coordinator.open(.settings(entryID: id))
            XCTAssertEqual(coordinator.settingsRouter.path, path, id)
            XCTAssertEqual(coordinator.settingsRouter.highlight?.anchor, anchor, id)
        }
    }

    func testRepeatedSettingsTipFlashesAgain() throws {
        let coordinator = NavigationCoordinator()
        coordinator.open(.settings(entryID: TipSettingsEntryID.reminders))
        let first = try XCTUnwrap(coordinator.settingsRouter.highlight?.token)
        coordinator.open(.settings(entryID: TipSettingsEntryID.reminders))
        XCTAssertNotEqual(coordinator.settingsRouter.highlight?.token, first)
    }

    func testUnknownSettingsEntryJustOpensSettings() throws {
        let coordinator = NavigationCoordinator()
        coordinator.settingsRouter.show(try XCTUnwrap(SettingsCatalog.entry(id: "theme")))
        coordinator.open(.settings(entryID: "not-a-setting"))
        XCTAssertEqual(coordinator.selectedTab, .settings)
        XCTAssertTrue(coordinator.settingsRouter.path.isEmpty)
    }

    func testGentlePlansIsSearchable() {
        XCTAssertTrue(SettingsSearch.results(for: "pacing").contains { $0.id == TipSettingsEntryID.gentlePlans })
        XCTAssertTrue(SettingsSearch.results(for: "gentle").contains { $0.id == TipSettingsEntryID.gentlePlans })
    }

    func testPendingDestinationIsOnlyClaimedByItsOwner() {
        let coordinator = NavigationCoordinator()
        coordinator.open(.todayFlare)

        let settingsClaim = coordinator.consumePendingTipDestination { destination in
            if case .settings = destination { return true }
            return destination == .settingsSearch
        }
        XCTAssertNil(settingsClaim)
        XCTAssertEqual(coordinator.pendingTipDestination, .todayFlare)

        let todayClaim = coordinator.consumePendingTipDestination { $0 == .todayFlare || $0 == .todayNotes }
        XCTAssertEqual(todayClaim, .todayFlare)
        XCTAssertNil(coordinator.pendingTipDestination)
    }

    func testNewTipReplacesAnUnhandledOne() {
        let coordinator = NavigationCoordinator()
        coordinator.open(.todayNotes)
        coordinator.open(.history)
        XCTAssertNil(coordinator.pendingTipDestination)
        XCTAssertEqual(coordinator.selectedTab, .history)
    }

    func testDestinationsRoundTripThroughCodable() throws {
        let encoded = try JSONEncoder().encode(TipDestination.allKnown)
        XCTAssertEqual(try JSONDecoder().decode([TipDestination].self, from: encoded), TipDestination.allKnown)
    }
}
