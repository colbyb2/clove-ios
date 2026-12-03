#if DEBUG
import XCTest
@testable import Clove

/// Covers the key-clearing helpers behind the Developer Menu's reset actions. Each test uses a
/// throwaway defaults suite, so `UserDefaults.standard` and `DatabaseManager.shared` are never touched.
@MainActor
final class DevStateActionsTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "dev.state.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testWipeKeepsDevKeysAndRemovesEveryOtherKey() {
        defaults.set("saved-scenario", forKey: "dev.dataLab.savedScenario")
        defaults.set(Date(timeIntervalSince1970: 100), forKey: "dev.clock.override")
        defaults.set(true, forKey: Constants.ONBOARDING_FLAG)
        defaults.set("#3366FF", forKey: Constants.SELECTED_COLOR)

        DevStateActions.wipeAppDefaults(defaults, domain: suiteName)

        XCTAssertEqual(defaults.string(forKey: "dev.dataLab.savedScenario"), "saved-scenario")
        XCTAssertEqual(defaults.object(forKey: "dev.clock.override") as? Date, Date(timeIntervalSince1970: 100))
        XCTAssertNil(defaults.object(forKey: Constants.ONBOARDING_FLAG))
        XCTAssertNil(defaults.object(forKey: Constants.SELECTED_COLOR))
    }

    func testSnapshotOnlyIncludesDevPrefixedKeys() {
        defaults.set(1, forKey: "dev.one")
        defaults.set(2, forKey: "developer.notDev")
        defaults.set(3, forKey: Constants.TIMEPERIOD)

        let snapshot = DevStateActions.snapshotDevKeys(in: defaults)

        XCTAssertEqual(Set(snapshot.keys).intersection(["dev.one", "developer.notDev", Constants.TIMEPERIOD]), ["dev.one"])
    }

    func testNewInstallStateMarksWhatsNewSeenAndClearsTipHistory() {
        let tip = TipCatalog.all[0]
        TipStore(defaults: defaults).set(.retired, for: tip)
        defaults.set(false, forKey: TipStore.enabledKey)

        DevStateActions.applyNewInstallPopupState(in: defaults)

        for popup in WhatsNewContent.allWhatsNewPopups {
            XCTAssertTrue(defaults.bool(forKey: popup.id), "\(popup.id) should be pre-dismissed for a new install")
        }
        XCTAssertTrue(TipStore(defaults: defaults).states.isEmpty)
        XCTAssertNil(defaults.object(forKey: TipStore.enabledKey))
    }

    func testClearPopupSeenFlagsResetsOnlyTheRequestedPopups() {
        let terms = Popups.all.filter { $0.type == .terms }
        let whatsNew = WhatsNewContent.allWhatsNewPopups
        for popup in terms + whatsNew {
            defaults.set(true, forKey: popup.id)
        }

        DevStateActions.clearPopupSeenFlags(terms, in: defaults)

        XCTAssertFalse(terms.contains { defaults.bool(forKey: $0.id) })
        XCTAssertTrue(whatsNew.allSatisfy { defaults.bool(forKey: $0.id) })
    }

    func testClearTutorialCompletionRemovesEveryTutorialButNothingElse() {
        for tutorial in DevStateActions.tutorials {
            defaults.set(true, forKey: tutorial.id)
        }
        defaults.set(true, forKey: "unrelated.flag")

        DevStateActions.clearTutorialCompletion(DevStateActions.tutorials, in: defaults)

        XCTAssertFalse(DevStateActions.tutorials.contains { defaults.bool(forKey: $0.id) })
        XCTAssertTrue(defaults.bool(forKey: "unrelated.flag"))
    }

    func testClearOnboardingProgressRemovesFlagAndDraftOnly() {
        defaults.set(true, forKey: Constants.ONBOARDING_FLAG)
        defaults.set(Data([0x01]), forKey: DevStateActions.onboardingDraftKey)
        defaults.set(true, forKey: Constants.HIDE_INACTIVE_METRICS)

        DevStateActions.clearOnboardingProgress(in: defaults)

        XCTAssertNil(defaults.object(forKey: Constants.ONBOARDING_FLAG))
        XCTAssertNil(defaults.object(forKey: DevStateActions.onboardingDraftKey))
        XCTAssertTrue(defaults.bool(forKey: Constants.HIDE_INACTIVE_METRICS))
    }

    func testResetTipsClearsHistoryAndDebugOverrides() {
        let tip = TipCatalog.all[0]
        TipStore(defaults: defaults).set(.retired, for: tip)
        defaults.set(tip.id, forKey: TipDebugOverrides.forcedKey)
        defaults.set("cursor", forKey: TipDebugOverrides.cursorKey)
        defaults.set(true, forKey: TipDebugOverrides.ignoreKey)

        DevStateActions.resetTips(in: defaults)

        XCTAssertTrue(TipStore(defaults: defaults).states.isEmpty)
        XCTAssertNil(defaults.object(forKey: TipDebugOverrides.forcedKey))
        XCTAssertNil(defaults.object(forKey: TipDebugOverrides.cursorKey))
        XCTAssertNil(defaults.object(forKey: TipDebugOverrides.ignoreKey))
    }

    func testEraseLoggedDataRemovesLogsButKeepsSettingsAndSymptoms() throws {
        let database = try TestDatabaseManager()
        try database.write { db in
            try DailyLog(id: 1, date: Date(), dayKey: "2023-06-10", mood: 4).insert(db)
            try TrackedSymptom(name: "Headache").insert(db)
        }
        let settingsBefore = try database.read { try UserSettings.fetchCount($0) }

        try DevStateActions.eraseLoggedData(using: database)

        try database.read { db in
            XCTAssertEqual(try DailyLog.fetchCount(db), 0)
            XCTAssertEqual(try TrackedSymptom.fetchCount(db), 1)
            XCTAssertEqual(try UserSettings.fetchCount(db), settingsBefore)
        }
    }

    func testClearForcedTipLeavesIgnoreGatesAlone() {
        defaults.set(TipCatalog.all[0].id, forKey: TipDebugOverrides.forcedKey)
        defaults.set(true, forKey: TipDebugOverrides.ignoreKey)

        DevStateActions.clearForcedTip(in: defaults)

        XCTAssertNil(defaults.object(forKey: TipDebugOverrides.forcedKey))
        XCTAssertTrue(defaults.bool(forKey: TipDebugOverrides.ignoreKey))
    }
}
#endif
