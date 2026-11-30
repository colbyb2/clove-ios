import Foundation

enum TipActions {
    /// Opens the destination a tip's "Show me" button points at.
    static var open: (TipDestination) -> Void = { NavigationCoordinator.shared.open($0) }
}
