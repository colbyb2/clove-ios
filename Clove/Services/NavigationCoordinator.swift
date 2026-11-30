import SwiftUI

/// The app's top-level tabs, in tab bar order.
enum AppTab: Int, Hashable, CaseIterable {
    case today
    case insights
    case history
    case search
    case settings
}

/// A screen the Insights tab can push by value.
enum InsightsRoute: Hashable {
    /// The Discover screen (`AdvancedDiscoveryView`).
    case discover
    /// Discover's Watching page, scrolled to and highlighting "Your questions" (saved hypotheses).
    case hypotheses
}

/// Coordinates navigation between different tabs and views
@Observable
class NavigationCoordinator {
    static let shared = NavigationCoordinator()

    /// Currently selected tab
    var selectedTab: AppTab = .today

    /// Date to navigate to in TodayView
    var targetDate: Date?

    /// Settings navigation path and highlight. Lives here so code outside Settings can open an entry.
    let settingsRouter = SettingsRouter()

    /// Insights navigation path.
    var insightsPath: [InsightsRoute] = []

    /// A tip destination that still needs work from the view that owns it (sheet, scroll, focus).
    /// The owning view clears it once handled.
    var pendingTipDestination: TipDestination?

    init() {}
    
    /// Navigate to the Today tab and set a specific date for editing
    func editDayInTodayView(date: Date) {
        targetDate = date
        selectedTab = .today
    }
    
    /// Clear the target date (called when TodayView loads the target date)
    func clearTargetDate() {
        targetDate = nil
    }
}
