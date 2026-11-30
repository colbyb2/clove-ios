import XCTest
@testable import Clove

final class TipActionsTests: XCTestCase {
    override func tearDown() {
        NavigationCoordinator.shared.selectedTab = .today
        super.tearDown()
    }

    func testDefaultOpenSelectsTabForTabDestination() {
        NavigationCoordinator.shared.selectedTab = .today
        TipActions.open(.history)
        XCTAssertEqual(NavigationCoordinator.shared.selectedTab, .history)
    }

    func testDefaultOpenNavigatesToSettingsDestination() {
        NavigationCoordinator.shared.selectedTab = .today
        TipActions.open(.settings(entryID: TipSettingsEntryID.theme))
        XCTAssertEqual(NavigationCoordinator.shared.selectedTab, .settings)
    }
}
