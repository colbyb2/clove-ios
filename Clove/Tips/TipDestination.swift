import Foundation

/// Where a tip's "Show me" sends the user. Shared by tip navigation and the tip engine.
enum TipDestination: Hashable, Codable, Sendable {
    case history
    case search
    case insightsHypotheses
    case todayNotes
    case todayFlare
    case settingsSearch
    case settings(entryID: String)
}
