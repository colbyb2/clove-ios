import Foundation

/// Settings catalog ids that tips can open with `TipDestination.settings(entryID:)`.
enum TipSettingsEntryID {
    static let theme = "theme"
    static let arrangeToday = "arrangeToday"
    static let backup = "backupData"
    static let exportData = "exportData"
    static let reminders = "reminders"
    static let manageMedications = "manageMedications"
    static let gentlePlans = "gentlePlans"
    /// Screen-level alternatives: open the screen and flash it, without a row highlight.
    static let yourData = "yourData"
    static let whatToTrack = "whatToTrack"

    static let all = [
        theme, arrangeToday, backup, exportData, reminders, manageMedications, gentlePlans,
        yourData, whatToTrack
    ]
}

extension TipDestination {
    /// The tab a destination lives on.
    var tab: AppTab {
        switch self {
        case .history: .history
        case .search: .search
        case .insightsHypotheses: .insights
        case .todayNotes, .todayFlare: .today
        case .settingsSearch, .settings: .settings
        }
    }

    /// True when the view that owns the destination must finish it (sheet, scroll, focus)
    /// after the tab switch, via `NavigationCoordinator.pendingTipDestination`.
    var needsViewHandling: Bool {
        switch self {
        case .todayNotes, .todayFlare, .settingsSearch, .settings: true
        case .history, .search, .insightsHypotheses: false
        }
    }

    /// Every destination a tip can use, one per settings entry. Used by tests to cover the whole contract.
    static var allKnown: [TipDestination] {
        [.history, .search, .insightsHypotheses, .todayNotes, .todayFlare, .settingsSearch]
            + TipSettingsEntryID.all.map { .settings(entryID: $0) }
    }
}

extension NavigationCoordinator {
    /// Opens a tip's destination. Switches tab and sets any navigation path synchronously;
    /// sheets, scrolling, and search focus finish in the owning view through `pendingTipDestination`.
    /// Never changes logged data: the flare tip only scrolls to and highlights the toggle.
    func open(_ destination: TipDestination) {
        switch destination {
        case .history, .search, .todayNotes, .todayFlare:
            break
        case .insightsHypotheses:
            insightsPath = [.discover, .hypotheses]
        case .settingsSearch:
            settingsRouter.highlight = nil
            settingsRouter.path = []
        case .settings(let entryID):
            if let entry = SettingsCatalog.entry(id: entryID) {
                settingsRouter.show(entry)
            } else {
                settingsRouter.path = []
            }
        }
        pendingTipDestination = destination.needsViewHandling ? destination : nil
        selectedTab = destination.tab
    }

    /// Returns and clears the pending destination when `handles` claims it.
    @discardableResult
    func consumePendingTipDestination(where handles: (TipDestination) -> Bool) -> TipDestination? {
        guard let pending = pendingTipDestination, handles(pending) else { return nil }
        pendingTipDestination = nil
        return pending
    }
}
