import XCTest
@testable import Clove

final class TipSchedulerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)
    private var ready: TipContext {
        var value = TipContext()
        value.onboardingComplete = true
        value.installDate = now.addingTimeInterval(-4 * 86400)
        value.viewingToday = true
        return value
    }

    func testGatesAndBoundaries() {
        let gates: [(String, (inout TipContext) -> Void)] = [
            ("onboarding", { $0.onboardingComplete = false }),
            ("opt out", { $0.tipsEnabled = false }),
            ("install age", { $0.installDate = self.now.addingTimeInterval(-3 * 86400 + 1) }),
            ("missing install", { $0.installDate = nil }),
            ("past date", { $0.viewingToday = false }),
            ("flare", { $0.flareToday = true }),
            ("popup", { $0.popupOpen = true }),
            ("restore", { $0.lastRestoredAt = self.now.addingTimeInterval(-72 * 3600 + 1) }),
            ("cooldown", { $0.lastShownAt = self.now.addingTimeInterval(-3 * 86400 + 1) })
        ]
        XCTAssertNotNil(TipScheduler.nextTip(now: now, context: ready))
        for (name, mutate) in gates {
            var context = ready
            mutate(&context)
            XCTAssertNil(TipScheduler.nextTip(now: now, context: context), name)
        }
        var boundary = ready
        boundary.installDate = now.addingTimeInterval(-3 * 86400)
        boundary.lastShownAt = now.addingTimeInterval(-3 * 86400)
        boundary.lastRestoredAt = now.addingTimeInterval(-72 * 3600)
        XCTAssertNotNil(TipScheduler.nextTip(now: now, context: boundary))
    }

    func testSelectionAndSameDay() throws {
        let first = try XCTUnwrap(TipCatalog.all.first)
        let second = TipCatalog.all[1]
        var context = ready
        context.states[first.id] = .notNow(until: now.addingTimeInterval(30 * 86400))
        XCTAssertEqual(TipScheduler.nextTip(now: now, context: context)?.id, second.id)
        context.states[first.id] = .retired
        XCTAssertEqual(TipScheduler.nextTip(now: now, context: context)?.id, second.id)
        context.states = [:]
        context.ineligible.insert(first.eligibility)
        XCTAssertEqual(TipScheduler.nextTip(now: now, context: context)?.id, second.id)
        context.ineligible = []
        context.shownTipID = second.id
        context.shownDay = now
        context.lastShownAt = now
        XCTAssertEqual(TipScheduler.nextTip(now: now, context: context)?.id, second.id)
        context.states[second.id] = .retired
        XCTAssertNil(TipScheduler.nextTip(now: now, context: context))
        context.shownDay = now.addingTimeInterval(-31 * 86400)
        context.lastShownAt = now.addingTimeInterval(-31 * 86400)
        context.states = [first.id: .notNow(until: now)]
        XCTAssertEqual(TipScheduler.nextTip(now: now, context: context)?.id, first.id)
    }

    func testStorePersistsAndResets() throws {
        let suite = "TipStoreTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TipStore(defaults: defaults)
        let tip = try XCTUnwrap(TipCatalog.all.first)
        XCTAssertTrue(store.enabled)
        store.shown(tip, now: now)
        XCTAssertTrue(store.isFirst(tip))
        store.set(.notNow(until: now.addingTimeInterval(30 * 86400)), for: tip)
        XCTAssertEqual(store.states[tip.id], .notNow(until: now.addingTimeInterval(30 * 86400)))
        store.set(.retired, for: tip)
        XCTAssertEqual(store.states[tip.id], .retired)
        store.turnOff()
        XCTAssertFalse(store.enabled)
        store.resetForNewInstall()
        XCTAssertTrue(store.enabled)
        XCTAssertTrue(store.states.isEmpty)
        XCTAssertFalse(store.isFirst(tip))
    }

#if DEBUG
    func testDebugOverridesRequireActiveFlag() throws {
        var context = ready
        context.installDate = now
        context.flareToday = true
        context.popupOpen = true
        context.lastShownAt = now
        let forced = try XCTUnwrap(TipCatalog.all.last)
        XCTAssertNil(TipDebugOverrides.select(now: now, context: context, active: false, ignoreGates: true, forcedID: forced.id))
        XCTAssertEqual(TipDebugOverrides.select(now: now, context: context, active: true, ignoreGates: true)?.id, TipCatalog.all.first?.id)
        XCTAssertEqual(TipDebugOverrides.select(now: now, context: context, active: true, ignoreGates: false, forcedID: forced.id)?.id, forced.id)
        context.states[TipCatalog.all[0].id] = .retired
        XCTAssertEqual(TipDebugOverrides.nextEligible(now: now, context: context, after: nil)?.id, TipCatalog.all[1].id)
        XCTAssertEqual(TipDebugOverrides.nextEligible(now: now, context: context, after: TipCatalog.all[1].id)?.id, TipCatalog.all[2].id)
    }
#endif

    func testCatalogIntegrity() {
        XCTAssertEqual(Set(TipCatalog.all.map(\.id)).count, TipCatalog.all.count)
        for tip in TipCatalog.all {
            XCTAssertTrue(tip.id.hasPrefix("tip."))
            XCTAssertTrue(tip.id.hasSuffix(".v1"))
            XCTAssertFalse(tip.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(tip.icon.isEmpty)
            if case .settings(let id) = tip.destination { XCTAssertNotNil(SettingsCatalog.entry(id: id), id) }
        }
    }
}
