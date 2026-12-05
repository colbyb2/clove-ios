import Foundation
import GRDB
import SwiftUI

final class TipStore {
    static let enabledKey = "tipsEnabled"
    static let backupKey = "lastBackupCreatedAt"
    static let csvKey = "hasExportedCSV"
    static let restoredKey = "lastRestoredAt"
    private let defaults: UserDefaults
    private let statesKey = "tipStates"
    private let lastShownKey = "tipLastShownAt"
    private let shownIDKey = "tipShownID"
    private let shownDayKey = "tipShownDay"
    private let firstIDKey = "tipFirstID"

    private let usageCache: TipRecordUsageCache
    private let currentRevision: () -> UInt64
    private let loadUsage: () throws -> TipRecordUsage

    init(
        defaults: UserDefaults = .standard,
        usageCache: TipRecordUsageCache = .shared,
        currentRevision: @escaping () -> UInt64 = { AnalyticsRevisionSource.shared.currentRevision },
        loadUsage: @escaping () throws -> TipRecordUsage = { try TipRecordUsage.load(from: DatabaseManager.shared) }
    ) {
        self.defaults = defaults
        self.usageCache = usageCache
        self.currentRevision = currentRevision
        self.loadUsage = loadUsage
    }
    func resetForNewInstall() {
        for key in [Self.enabledKey, Self.backupKey, Self.csvKey, Self.restoredKey, statesKey, lastShownKey, shownIDKey, shownDayKey, firstIDKey] {
            defaults.removeObject(forKey: key)
        }
    }
#if DEBUG
    func resetTipHistory() {
        for key in [Self.enabledKey, statesKey, lastShownKey, shownIDKey, shownDayKey, firstIDKey] { defaults.removeObject(forKey: key) }
    }
#endif
    var enabled: Bool { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
    var states: [String: TipDisposition] {
        guard let data = defaults.data(forKey: statesKey) else { return [:] }
        return (try? JSONDecoder().decode([String: TipDisposition].self, from: data)) ?? [:]
    }
    func shown(_ tip: Tip, now: Date) {
        if defaults.string(forKey: shownIDKey) == tip.id,
           let day = defaults.object(forKey: shownDayKey) as? Date,
           Calendar.current.isDate(day, inSameDayAs: now) { return }
        if defaults.string(forKey: firstIDKey) == nil { defaults.set(tip.id, forKey: firstIDKey) }
        defaults.set(tip.id, forKey: shownIDKey)
        defaults.set(now, forKey: shownDayKey)
        defaults.set(now, forKey: lastShownKey)
    }
    func isFirst(_ tip: Tip) -> Bool { defaults.string(forKey: firstIDKey) == tip.id }
    func set(_ state: TipDisposition, for tip: Tip) {
        var updated = states
        updated[tip.id] = state
        defaults.set(try? JSONEncoder().encode(updated), forKey: statesKey)
    }
    func turnOff() { defaults.set(false, forKey: Self.enabledKey) }

    /// Eligibility for catalog entries whose visibility depends on existing preferences.
    static func additionalIneligibility(defaults: UserDefaults, settings: UserSettings, layout: TodayLayoutPreferences) -> Set<TipEligibility> {
        var result: Set<TipEligibility> = []
        if defaults.bool(forKey: Constants.FOCUSED_CHECK_IN) { result.insert(.focused) }
        let insightsEnabled = defaults.object(forKey: Constants.UNIFIED_ANALYTICS_ENABLED) as? Bool ?? true
        let discoveryEnabled = defaults.object(forKey: Constants.INSIGHTS_SMART_INSIGHTS) as? Bool ?? true
        if !insightsEnabled || !discoveryEnabled {
            result.formUnion([.insightsMetrics, .insightsCompare, .insightsDiscover])
        }
        if !(defaults.object(forKey: Constants.INSIGHTS_METRIC_CHARTS) as? Bool ?? true) { result.insert(.insightsMetrics) }
        if !(defaults.object(forKey: Constants.INSIGHTS_CORRELATIONS) as? Bool ?? true) { result.insert(.insightsCompare) }
        if settings.trackSleep { result.insert(.sleepSetup) }
        if settings.trackHydration { result.insert(.hydrationSetup) }
        if settings.trackCustomMetrics { result.insert(.customMetricsSetup) }
        if settings.trackCycle { result.insert(.cycleSetup) }
        if !settings.trackMeals || layout.hidden.contains(.meals) { result.insert(.foodFavorites) }
        if !settings.trackActivities || layout.hidden.contains(.activities) { result.insert(.activityFavorites) }
        return result
    }

    func context(now: Date, viewingToday: Bool, flareToday: Bool, popupOpen: Bool, settings: UserSettings, layout: TodayLayoutPreferences) -> TipContext? {
        var context = TipContext()
        context.onboardingComplete = defaults.bool(forKey: Constants.ONBOARDING_FLAG)
        context.tipsEnabled = enabled
        context.installDate = defaults.object(forKey: Constants.APP_INSTALL_DATE) as? Date
        context.viewingToday = viewingToday
        context.flareToday = flareToday
        context.popupOpen = popupOpen
        context.lastRestoredAt = defaults.object(forKey: Self.restoredKey) as? Date
        context.lastShownAt = defaults.object(forKey: lastShownKey) as? Date
        context.shownTipID = defaults.string(forKey: shownIDKey)
        context.shownDay = defaults.object(forKey: shownDayKey) as? Date
        context.states = states
        context.appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        if let color = defaults.string(forKey: Constants.SELECTED_COLOR), !color.isEmpty, color != CloveColors.accent.toString() { context.ineligible.insert(.accent) }
        if defaults.bool(forKey: Constants.PACING_PLANS_ENABLED) { context.ineligible.insert(.pacing) }
        if layout != .default { context.ineligible.insert(.layout) }
        if let date = defaults.object(forKey: Self.backupKey) as? Date, now.timeIntervalSince(date) < 30 * 86400 { context.ineligible.insert(.backup) }
        if defaults.bool(forKey: Self.csvKey) { context.ineligible.insert(.csv) }
        if !(defaults.object(forKey: Constants.UNIFIED_ANALYTICS_ENABLED) as? Bool ?? true) || !(defaults.object(forKey: Constants.INSIGHTS_SMART_INSIGHTS) as? Bool ?? true) { context.ineligible.insert(.hypotheses) }
        context.ineligible.formUnion(Self.additionalIneligibility(defaults: defaults, settings: settings, layout: layout))
        if !settings.trackNotes || layout.hidden.contains(.notes) { context.ineligible.insert(.notes) }
        if !settings.showFlareToggle || layout.hidden.contains(.flare) { context.ineligible.insert(.flare) }
        if NotificationStore.shared.notifications.contains(where: \.isEnabled) { context.ineligible.insert(.reminders) }
        do {
            let used = try usageCache.usage(revision: currentRevision(), now: now, load: loadUsage)
            if used.hasNotes { context.ineligible.insert(.notes) }
            if used.hasHypotheses { context.ineligible.insert(.hypotheses) }
            if used.hasFlareDay { context.ineligible.insert(.flare) }
            if !used.hasMedications { context.ineligible.insert(.medication) }
        } catch { return nil }
        return context
    }
}

/// Records that make some tips unnecessary because the person already uses the feature.
struct TipRecordUsage: Equatable {
    var hasNotes = false
    var hasHypotheses = false
    var hasFlareDay = false
    var hasMedications = false

    static func load(from databaseManager: DatabaseManager) throws -> TipRecordUsage {
        try databaseManager.read { db in
            TipRecordUsage(
                hasNotes: try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM dailyLog WHERE length(trim(notes)) > 0 LIMIT 1)") ?? false,
                hasHypotheses: try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM savedHypothesis LIMIT 1)") ?? false,
                hasFlareDay: try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM dailyLog WHERE isFlareDay = 1 LIMIT 1)") ?? false,
                hasMedications: try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM trackedMedication LIMIT 1)") ?? false
            )
        }
    }
}

/// Today asks for the current tip on every redraw, including each tick of a rating slider.
/// Running the usage queries each time scanned the daily log on the main thread, so the
/// result is kept until analytics data changes (daily logs, medications, imports) or
/// `maxAge` passes. The age limit covers writes that do not bump the revision, such as
/// saving a hypothesis.
final class TipRecordUsageCache {
    static let shared = TipRecordUsageCache()
    static let maxAge: TimeInterval = 60

    private let lock = NSLock()
    private var cached: (revision: UInt64, loadedAt: Date, usage: TipRecordUsage)?

    func usage(revision: UInt64, now: Date, load: () throws -> TipRecordUsage) throws -> TipRecordUsage {
        let hit: TipRecordUsage? = lock.withLock {
            guard let cached, cached.revision == revision,
                  now >= cached.loadedAt, now.timeIntervalSince(cached.loadedAt) < Self.maxAge else { return nil }
            return cached.usage
        }
        if let hit { return hit }
        let usage = try load()
        lock.withLock { cached = (revision, now, usage) }
        return usage
    }
}
