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
        Tip(id: "tip.appearance.accent.v1", body: "Choose an accent color that feels like yours.", icon: "paintpalette", destination: .settings(entryID: "theme"), minAppVersion: "1.8", eligibility: .accent),
        Tip(id: "tip.today.arrange.v1", body: "Arrange Today lets you put your trackers in the order that works for you.", icon: "rectangle.3.group", destination: .settings(entryID: "arrangeToday"), minAppVersion: "1.8", eligibility: .layout),
        Tip(id: "tip.plans.gentle.v1", body: "Gentle Plans gives you a place to make room for the things you want to do.", icon: "leaf", destination: .settings(entryID: "whatToTrack"), minAppVersion: "1.8", eligibility: .pacing),
        Tip(id: "tip.data.backup.v1", body: "A Clove backup keeps a copy of your records that you can restore later.", icon: "externaldrive", destination: .settings(entryID: "yourData"), minAppVersion: "1.8", eligibility: .backup),
        Tip(id: "tip.data.csv.v1", body: "You can export a spreadsheet of your records to share with your care team.", icon: "tablecells", destination: .settings(entryID: "exportData"), minAppVersion: "1.8", eligibility: .csv),
        Tip(id: "tip.today.flare.v1", body: "You can mark a flare day to see it alongside your other records.", icon: "exclamationmark.triangle", destination: .todayFlare, minAppVersion: "1.8", eligibility: .flare),
        Tip(id: "tip.history.browse.v1", body: "History lets you look back through your daily records.", icon: "calendar", destination: .history, minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.search.records.v1", body: "Search can help you find a detail in your past records.", icon: "magnifyingglass", destination: .search, minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.settings.search.v1", body: "Search in Settings helps you find a preference by name.", icon: "magnifyingglass", destination: .settingsSearch, minAppVersion: "1.8", eligibility: .always),
        Tip(id: "tip.reminders.logging.v1", body: "You can set a reminder for a time that suits your routine.", icon: "bell", destination: .settings(entryID: "reminders"), minAppVersion: "1.8", eligibility: .reminders),
        Tip(id: "tip.medications.stopped.v1", body: "Stopping a medication keeps its history in Clove.", icon: "pills", destination: .settings(entryID: "manageMedications"), minAppVersion: "1.8", eligibility: .medication)
    ]
}
