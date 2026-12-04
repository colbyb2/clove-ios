import XCTest
@testable import Clove

final class AnnouncementStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "AnnouncementStoreTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testMedicationNoticeShowsOnceWhenEnabledOnFirstOpen() {
        var settings = UserSettings.default
        settings.trackMeds = true
        let firstOpen = AnnouncementStore(defaults: defaults).evaluate(
            AnnouncementContent.all, settings: settings, isExistingUser: true
        )
        XCTAssertEqual(firstOpen.map(\.id), ["medication-past-day-fix-1-8"])
        // A new store models a later launch, even without dismissing the popup.
        XCTAssertTrue(AnnouncementStore(defaults: defaults).evaluate(
            AnnouncementContent.all, settings: settings, isExistingUser: true
        ).isEmpty)
    }

    func testEnablingMedicationsAfterFirstOpenDoesNotShowOldNotice() {
        var settings = UserSettings.default
        let store = AnnouncementStore(defaults: defaults)
        XCTAssertTrue(store.evaluate(AnnouncementContent.all, settings: settings, isExistingUser: true).isEmpty)
        settings.trackMeds = true
        XCTAssertTrue(AnnouncementStore(defaults: defaults).evaluate(
            AnnouncementContent.all, settings: settings, isExistingUser: true
        ).isEmpty)
    }

    func testNewInstallConsumesNoticeBeforeOnboardingEnablesMedicationTracking() {
        let store = AnnouncementStore(defaults: defaults)
        XCTAssertTrue(store.evaluate(AnnouncementContent.all, settings: .default, isExistingUser: false).isEmpty)
        var settings = UserSettings.default
        settings.trackMeds = true
        XCTAssertTrue(store.evaluate(AnnouncementContent.all, settings: settings, isExistingUser: true).isEmpty)
    }

    func testAllUsersCustomAudienceAndNewAnnouncementIDs() {
        let general = Announcement(id: "general", icon: "megaphone", title: "News", message: "Hello")
        let targeted = Announcement(
            id: "custom", icon: "moon", title: "Sleep", message: "Hello",
            audience: { $0.trackSleep && !$0.trackMeds }
        )
        var settings = UserSettings.default
        settings.trackSleep = true
        let store = AnnouncementStore(defaults: defaults)
        XCTAssertEqual(store.evaluate([general, targeted], settings: settings, isExistingUser: true).map(\.id), ["general", "custom"])
        let later = Announcement(id: "later", icon: "megaphone", title: "News", message: "Hello again")
        XCTAssertEqual(store.evaluate([general, targeted, later], settings: settings, isExistingUser: true).map(\.id), ["later"])
    }

    func testGeneralAnnouncementCanIncludeNewUsers() {
        let announcement = Announcement(id: "welcome", icon: "leaf", title: "Welcome", message: "Hello")
        XCTAssertEqual(AnnouncementStore(defaults: defaults).evaluate(
            [announcement], settings: .default, isExistingUser: false
        ).map(\.id), ["welcome"])
    }
}
