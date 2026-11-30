import Foundation

struct Tip: Identifiable {
    let id: String
    var title: String? = nil
    let body: String
    let icon: String
    let destination: TipDestination
    let minAppVersion: String
    let eligibility: TipEligibility
}

enum TipEligibility: Hashable {
    case always, accent, pacing, notes, hypotheses, layout, backup, csv, flare, reminders, medication
    case focused, insightsMetrics, insightsCompare, insightsDiscover
    case sleepSetup, hydrationSetup, customMetricsSetup, cycleSetup, foodFavorites, activityFavorites
}

enum TipDisposition: Codable, Equatable {
    case notNow(until: Date)
    case retired
}

struct TipContext {
    var onboardingComplete = false
    var tipsEnabled = true
    var installDate: Date?
    var viewingToday = false
    var flareToday = false
    var popupOpen = false
    var lastRestoredAt: Date?
    var lastShownAt: Date?
    var shownTipID: String?
    var shownDay: Date?
    var states: [String: TipDisposition] = [:]
    var ineligible: Set<TipEligibility> = []
    var appVersion = "1.8"
}

enum TipScheduler {
    static func nextTip(now: Date, context: TipContext, catalog: [Tip] = TipCatalog.all, calendar: Calendar = .current) -> Tip? {
        guard context.onboardingComplete, context.tipsEnabled, let installed = context.installDate,
              now.timeIntervalSince(installed) >= 3 * 86400, context.viewingToday,
              !context.flareToday, !context.popupOpen,
              context.lastRestoredAt.map({ now.timeIntervalSince($0) >= 72 * 3600 }) ?? true else { return nil }
        func eligible(_ tip: Tip) -> Bool {
            guard !context.ineligible.contains(tip.eligibility),
                  context.appVersion.compare(tip.minAppVersion, options: .numeric) != .orderedAscending else { return false }
            switch context.states[tip.id] {
            case .retired: return false
            case .notNow(let until): return now >= until
            case nil: return true
            }
        }
        if let id = context.shownTipID, let day = context.shownDay, calendar.isDate(day, inSameDayAs: now) {
            return catalog.first { $0.id == id && eligible($0) }
        }
        guard context.lastShownAt.map({ now.timeIntervalSince($0) >= 3 * 86400 }) ?? true else { return nil }
        return catalog.first(where: eligible)
    }
}

enum TipCatalog {
    static let all: [Tip] = [
        Tip(id: "tip.today.notes.v1", body: "Notes give you a little space to capture what your day felt like.", icon: "note.text", destination: .todayNotes, minAppVersion: "1.8", eligibility: .notes),
        Tip(id: "tip.insights.hypotheses.v1", body: "You can save a question in Insights and explore how your data relates to it.", icon: "sparkles", destination: .insightsHypotheses, minAppVersion: "1.8", eligibility: .hypotheses),
        Tip(id: "tip.today.focused.v1", body: "Focused check-in shows only the trackers you have starred as essentials, with nothing required.", icon: "scope", destination: .settings(entryID: "focusedCheckIn"), minAppVersion: "1.8", eligibility: .focused),
        Tip(id: "tip.today.essentials.v1", body: "In Arrange Today, star the trackers you would like to see during a focused check-in.", icon: "star", destination: .settings(entryID: "focusedCheckIn"), minAppVersion: "1.8", eligibility: .focused),
        Tip(id: "tip.insights.metrics.v1", body: "In Insights, open Metrics to explore charts for the things you track.", icon: "chart.xyaxis.line", destination: .insightsHypotheses, minAppVersion: "1.8", eligibility: .insightsMetrics),
        Tip(id: "tip.insights.compare.v1", body: "In Insights, open Compare to explore how two recorded measures move together.", icon: "link", destination: .insightsHypotheses, minAppVersion: "1.8", eligibility: .insightsCompare),
        Tip(id: "tip.insights.correlation.v1", body: "A correlation in Compare describes a pattern in your records, not necessarily its cause.", icon: "chart.line.uptrend.xyaxis", destination: .insightsHypotheses, minAppVersion: "1.8", eligibility: .insightsCompare),
        Tip(id: "tip.insights.dateRange.v1", body: "Choose a date range at the top of Insights to explore a different part of your history.", icon: "calendar", destination: .insightsHypotheses, minAppVersion: "1.8", eligibility: .insightsDiscover),
        Tip(id: "tip.insights.discover.v1", body: "Discover in Insights offers patterns in your records to explore at your own pace.", icon: "sparkles", destination: .insightsHypotheses, minAppVersion: "1.8", eligibility: .insightsDiscover),
        Tip(id: "tip.appearance.accent.v1", body: "Choose an accent color that feels like yours.", icon: "paintpalette", destination: .settings(entryID: "theme"), minAppVersion: "1.8", eligibility: .accent),
        Tip(id: "tip.today.arrange.v1", body: "Arrange Today lets you put your trackers in the order that works for you.", icon: "rectangle.3.group", destination: .settings(entryID: "arrangeToday"), minAppVersion: "1.8", eligibility: .layout),
        Tip(id: "tip.plans.gentle.v1", body: "Gentle Plans gives you a place to make room for the things you want to do.", icon: "leaf", destination: .settings(entryID: "whatToTrack"), minAppVersion: "1.8", eligibility: .pacing),
        Tip(id: "tip.data.backup.v1", body: "A Clove backup keeps a copy of your records that you can restore later.", icon: "externaldrive", destination: .settings(entryID: "yourData"), minAppVersion: "1.8", eligibility: .backup),
        Tip(id: "tip.data.csv.v1", body: "You can export a spreadsheet of your records to share with your care team.", icon: "tablecells", destination: .settings(entryID: "exportData"), minAppVersion: "1.8", eligibility: .csv),
        Tip(id: "tip.today.flare.v1", body: "You can mark a flare day to see it alongside your other records.", icon: "exclamationmark.triangle", destination: .todayFlare, minAppVersion: "1.8", eligibility: .flare),
        Tip(id: "tip.history.browse.v1", body: "History lets you look back through your daily records.", icon: "calendar", destination: .history, minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.search.records.v1", body: "Search can help you find a detail in your past records.", icon: "magnifyingglass", destination: .search, minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.settings.search.v1", body: "Search in Settings helps you find a preference by name.", icon: "magnifyingglass", destination: .settingsSearch, minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.history.category.v1", body: "Choose a category in History to see one kind of record across the calendar.", icon: "calendar", destination: .history, minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.history.edit.v1", body: "Select a day in History and tap Edit to update what you recorded then.", icon: "calendar.badge.clock", destination: .history, minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.search.filters.v1", body: "Use Search filters to narrow your records by date or category.", icon: "line.3.horizontal.decrease.circle", destination: .search, minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.tracking.sleep.v1", body: "You can add Sleep to Today to record your bedtime and wake time.", icon: "bed.double", destination: .settings(entryID: "whatToTrack"), minAppVersion: "1.8", eligibility: .sleepSetup),
        Tip(id: "tip.tracking.hydration.v1", body: "You can add Hydration to Today and choose quick amounts and units that suit you.", icon: "drop", destination: .settings(entryID: "hydration"), minAppVersion: "1.8", eligibility: .hydrationSetup),
        Tip(id: "tip.tracking.customMetrics.v1", body: "Custom Metrics lets you make a tracker for something that matters to you.", icon: "slider.horizontal.3", destination: .settings(entryID: "customMetrics"), minAppVersion: "1.8", eligibility: .customMetricsSetup),
        Tip(id: "tip.tracking.cycle.v1", body: "You can turn on cycle tracking to record periods and see cycle history.", icon: "calendar.circle", destination: .settings(entryID: "cycle"), minAppVersion: "1.8", eligibility: .cycleSetup),
        Tip(id: "tip.foods.favorites.v1", body: "Star a saved food to keep it with your favorites.", icon: "star", destination: .settings(entryID: "foods"), minAppVersion: "1.8", eligibility: .foodFavorites),
        Tip(id: "tip.activities.favorites.v1", body: "Star a saved activity to keep it with your favorites.", icon: "star", destination: .settings(entryID: "activities"), minAppVersion: "1.8", eligibility: .activityFavorites),
        Tip(id: "tip.tracking.ratingControls.v1", body: "You can choose sliders or buttons for numbered ratings in What to Track.", icon: "slider.horizontal.3", destination: .settings(entryID: "ratingControls"), minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.tracking.choose.v1", body: "What to Track lets you choose which kinds of information appear on Today.", icon: "checklist", destination: .settings(entryID: "whatToTrack"), minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.insights.customize.v1", body: "You can choose which Insights sections appear on your dashboard.", icon: "slider.horizontal.3", destination: .settings(entryID: "dashboardComplexity"), minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.reminders.logging.v1", body: "You can set a reminder for a time that suits your routine.", icon: "bell", destination: .settings(entryID: "reminders"), minAppVersion: "1.8", eligibility: .reminders),
        Tip(id: "tip.medications.stopped.v1", body: "Stopping a medication keeps its history in Clove.", icon: "pills", destination: .settings(entryID: "manageMedications"), minAppVersion: "1.8", eligibility: .medication)
    ]
}
