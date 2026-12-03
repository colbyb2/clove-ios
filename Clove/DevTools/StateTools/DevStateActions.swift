#if DEBUG
import SwiftUI
import UserNotifications

/// Pure state actions for the Developer Menu. No layout lives here, so presets and other
/// screens can reuse them.
///
/// Popups, tutorials, onboarding and toasts render underneath the menu sheet. Anything
/// that shows UI goes through `afterMenuDismiss`, which closes the sheet first.
@MainActor
enum DevStateActions {

    // MARK: Keys and lists owned elsewhere

    /// `OnboardingViewModel.draftKey`. It is private there, so it is mirrored here.
    static let onboardingDraftKey = "cloveOnboardingDraftV2"

    /// Every tutorial defined in `Tutorials`. Add new tutorials here.
    static let tutorials: [Tutorial] = [
        Tutorials.TodayView,
        Tutorials.InsightsView,
        Tutorials.CalendarView,
        Tutorials.SearchView
    ]

    /// Tables that hold what the user logged. Settings, symptom and medication lists, custom
    /// metric and activity category definitions, and identity tables are kept on purpose.
    static let loggedDataTables = [
        "customDailyValue", "medicationHistoryEntry", "pacingPlanItem", "foodEntry",
        "activityEntry", "bowelMovement", "cycle", "savedAnalysis", "insightFeedback",
        "savedHypothesis", "dailyLog"
    ]

    // MARK: Menu presentation

    /// Closes the dev menu, waits for the sheet to animate away, then runs `action`.
    static func afterMenuDismiss(_ action: @escaping @MainActor () -> Void) {
        DevMenu.shared.dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            action()
        }
    }

    // MARK: Erase and reset

    /// Deletes the database, clears every app preference, and returns to onboarding,
    /// as if the app had been deleted and reinstalled. `dev.*` keys survive so Data Lab
    /// scenarios and the clock override keep working.
    static func factoryReset() throws {
        guard let bundleID = Bundle.main.bundleIdentifier else {
            throw DevStateError.missingBundleIdentifier
        }

        // Deletes the file and reruns the production migrations, so the database is usable right away.
        try DatabaseManager.shared.resetDatabase()

        wipeAppDefaults(.standard, domain: bundleID)
        applyNewInstallPopupState(in: .standard)

        NotificationManager.shared.cancelAllNotifications()
        // loadNotifications() leaves the in-memory list alone when the key is missing, so clear it directly.
        NotificationStore.shared.notifications = []

        Theme.shared.accent = CloveColors.accent
        closeOverlays()
        NavigationCoordinator.shared.selectedTab = .today
        NavigationCoordinator.shared.targetDate = nil
        AnalyticsRevisionSource.shared.bump(reason: .dataImport)

        DevMenu.shared.appState?.phase = .onboarding
        DevMenu.shared.dismiss()
    }

    /// Deletes logged data and keeps settings and the symptom and medication lists.
    static func eraseLoggedData(using database: DatabaseManaging = DatabaseManager.shared) throws {
        try database.write { db in
            // Lets child rows go in any order inside this transaction.
            try db.execute(sql: "PRAGMA defer_foreign_keys = ON")
            for table in loggedDataTables {
                try db.execute(sql: "DELETE FROM \(table)")
            }
        }
        AnalyticsRevisionSource.shared.bump(reason: .dataImport)
    }

    /// Clears one defaults domain while keeping `dev.*` keys. `domain` is the bundle identifier
    /// for the app. Tests pass a throwaway suite name.
    static func wipeAppDefaults(_ defaults: UserDefaults, domain: String) {
        let kept = snapshotDevKeys(in: defaults)
        defaults.removePersistentDomain(forName: domain)
        for (key, value) in kept {
            defaults.set(value, forKey: key)
        }
    }

    static func snapshotDevKeys(in defaults: UserDefaults) -> [String: Any] {
        defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("dev.") }
    }

    /// The new-install branch of `PopupManager.init`. Tip state is wiped and What's New is
    /// marked seen, so a fresh install doesn't open with old release notes.
    static func applyNewInstallPopupState(in defaults: UserDefaults) {
        TipStore(defaults: defaults).resetForNewInstall()
        for popup in WhatsNewContent.allWhatsNewPopups {
            defaults.set(true, forKey: popup.id)
        }
    }

    // MARK: Onboarding

    /// Sends the user back through onboarding and keeps their logs.
    ///
    /// Completing onboarding again saves `UserSettings.default`, which resets module settings
    /// to the recommended set. Symptoms are not deleted, but re-adding a name you already track
    /// creates a duplicate row. Medications are not touched.
    static func replayOnboarding() {
        clearOnboardingProgress(in: .standard)
        closeOverlays()
        DevMenu.shared.dismiss()
        DevMenu.shared.appState?.phase = .onboarding
    }

    static func clearOnboardingProgress(in defaults: UserDefaults) {
        defaults.removeObject(forKey: Constants.ONBOARDING_FLAG)
        defaults.removeObject(forKey: onboardingDraftKey)
    }

    // MARK: Popups

    /// Marks every What's New popup unseen. Popups check again on refresh, and the next one
    /// appears when the menu closes.
    static func resetWhatsNew() {
        clearPopupSeenFlags(WhatsNewContent.allWhatsNewPopups, in: .standard)
        PopupManager.shared.refresh()
    }

    /// Clears terms acceptance so the terms popup can appear again on the next check.
    static func resetTerms() {
        clearPopupSeenFlags(Popups.all.filter { $0.type == .terms }, in: .standard)
        PopupManager.shared.refresh()
    }

    /// Marks every popup unseen, including terms and What's New.
    static func resetAllPopups() {
        clearPopupSeenFlags(Popups.all, in: .standard)
        PopupManager.shared.refresh()
    }

    static func clearPopupSeenFlags(_ popups: [Popup], in defaults: UserDefaults) {
        for popup in popups {
            defaults.removeObject(forKey: popup.id)
        }
    }

    /// Shows a popup right away. Closing it marks it seen, as the real app does.
    static func showPopup(_ popup: Popup) {
        afterMenuDismiss { PopupManager.shared.currentPopup = popup }
    }

    // MARK: Tutorials

    static func resetAllTutorials() {
        clearTutorialCompletion(tutorials, in: .standard)
    }

    static func clearTutorialCompletion(_ tutorials: [Tutorial], in defaults: UserDefaults) {
        for tutorial in tutorials {
            defaults.removeObject(forKey: tutorial.id)
        }
    }

    /// Plays a tutorial regardless of whether it was completed. Finishing it marks it complete again.
    static func playTutorial(_ tutorial: Tutorial) {
        afterMenuDismiss { _ = TutorialManager.shared.resetTutorial(tutorial) }
    }

    // MARK: Tips

    /// Clears tip history and the debug overrides (forced tip, cursor, ignore gates).
    static func resetTips(in defaults: UserDefaults = .standard) {
        TipStore(defaults: defaults).resetTipHistory()
        clearTipOverrides(in: defaults)
    }

    static func clearForcedTip(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: TipDebugOverrides.forcedKey)
    }

    static func clearTipOverrides(in defaults: UserDefaults) {
        for key in [TipDebugOverrides.forcedKey, TipDebugOverrides.cursorKey, TipDebugOverrides.ignoreKey] {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: Review prompt

    /// Clears prompt history. This also restarts the 7-day install wait, because the install date is cleared.
    static func resetReviewPrompt() {
        AppReviewManager.shared.resetReviewState()
    }

    /// Calls StoreKit directly. The menu closes first so the system sheet isn't stacked under it.
    static func forceReviewPrompt() {
        afterMenuDismiss {
            Task { await AppReviewManager.shared.forcePromptForTesting() }
        }
    }

    static func printReviewEligibility() {
        Task { await AppReviewManager.shared.debugEligibilityStatus() }
    }

    // MARK: Notifications

    /// Schedules a local notification after `seconds`, requesting permission first if needed.
    /// While Clove is in the foreground, iOS doesn't show the banner, because the app has no
    /// notification-center delegate. Background the app to see it.
    static func scheduleTestNotification(after seconds: TimeInterval) async throws {
        guard await NotificationManager.shared.requestPermission() else {
            throw DevStateError.notificationsDenied
        }

        let content = UNMutableNotificationContent()
        content.title = "Clove test notification"
        content.body = "Scheduled from the Developer Menu."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        let request = UNNotificationRequest(
            identifier: "dev-test-notification-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        try await UNUserNotificationCenter.current().add(request)
    }

    static func pendingNotificationCount() async -> Int {
        await NotificationManager.shared.getScheduledNotifications().count
    }

    // MARK: Toasts

    /// Shows a sample toast after the menu closes, since toasts render under the sheet.
    static func showSampleToast(_ kind: DevSampleToast) {
        afterMenuDismiss {
            let toasts = ToastManager.shared
            switch kind {
            case .success:
                toasts.showToast(
                    message: "Saved to today’s log",
                    color: CloveColors.success,
                    icon: Image(systemName: "checkmark.circle.fill")
                )
            case .error:
                toasts.showToast(
                    message: "Couldn’t save. Your entry is still here, so try again.",
                    color: CloveColors.error,
                    icon: Image(systemName: "exclamationmark.triangle.fill"),
                    duration: 5
                )
            case .action:
                toasts.showToast(
                    message: "Symptom archived",
                    color: Theme.shared.accent,
                    icon: Image(systemName: "archivebox.fill"),
                    duration: 5,
                    actionTitle: "Undo"
                ) {
                    ToastManager.shared.showToast(
                        message: "Symptom restored",
                        color: CloveColors.success,
                        icon: Image(systemName: "arrow.uturn.backward.circle.fill")
                    )
                }
            case .long:
                toasts.showToast(
                    message: "This is a longer toast to check wrapping, the four-line limit, and how the card sits under the status bar. Swipe it away or let it time out.",
                    color: CloveColors.info,
                    icon: Image(systemName: "text.alignleft"),
                    duration: 6
                )
            }
        }
    }

    // MARK: Helpers

    /// Dismisses popups and closes any open tutorial so onboarding or a reset starts clean.
    private static func closeOverlays() {
        PopupManager.shared.dismissAll()
        let tutorial = TutorialManager.shared
        tutorial.open = false
        tutorial.currentTutorial = nil
        tutorial.currentStep = 0
    }
}

/// Sample toasts shown from the Popups & Tips screen.
enum DevSampleToast: CaseIterable, Identifiable {
    case success
    case error
    case action
    case long

    var id: Self { self }
}

enum DevStateError: LocalizedError {
    case missingBundleIdentifier
    case notificationsDenied

    var errorDescription: String? {
        switch self {
        case .missingBundleIdentifier:
            "The app has no bundle identifier, so its preferences can't be cleared."
        case .notificationsDenied:
            "Notifications are off for Clove. Turn them on in Settings to send a test."
        }
    }
}
#endif
