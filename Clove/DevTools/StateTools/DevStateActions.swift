#if DEBUG
import Foundation

// STUB — implemented by the "Onboarding, popups & tips" work stream.
// Pure actions (no UI) so presets and other screens can reuse them.
@MainActor
enum DevStateActions {
    /// Deletes all data, clears every app UserDefaults key, and returns to onboarding —
    /// equivalent to deleting and reinstalling the app.
    static func factoryReset() throws {}
}
#endif
