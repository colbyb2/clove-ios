#if DEBUG
import SwiftUI

/// "Popups & Tips": trigger any popup, tutorial, tip, toast, review prompt or notification.
struct DevPopupsTipsView: View {
    @Environment(DevMenu.self) private var devMenu
    @AppStorage(TipDebugOverrides.ignoreKey) private var ignoreTipGates = false
    @AppStorage(TipDebugOverrides.forcedKey) private var forcedTipID = ""
    @State private var status = DevStateStatus.load()
    @State private var pendingNotifications: Int?

    var body: some View {
        DevScreen("Popups & Tips") {
            popupsGroup
            tutorialsGroup
            tipsGroup
            toastsGroup
            reviewGroup
            notificationsGroup
        }
        .onAppear(perform: reload)
        .onChange(of: devMenu.reloadToken) { _, _ in reload() }
        .task { await refreshPendingCount() }
    }

    private func reload() {
        status = DevStateStatus.load()
    }

    private func refreshPendingCount() async {
        pendingNotifications = await DevStateActions.pendingNotificationCount()
    }

    // MARK: Popups

    private var popupsGroup: some View {
        DevGroup(
            "Popups",
            footer: "Closing a popup marks it seen, as the real app does."
        ) {
            ForEach(Popups.all + AnnouncementContent.all.map(\.popup)) { popup in
                DevActionRow(
                    icon: Self.icon(for: popup),
                    tint: Self.tint(for: popup),
                    title: popup.title,
                    subtitle: popupSubtitle(popup)
                ) {
                    DevStateActions.showPopup(popup)
                }
            }

            DevActionRow(
                icon: "arrow.counterclockwise",
                tint: .orange,
                title: "Reset all",
                subtitle: "Mark every popup unseen"
            ) {
                DevStateActions.resetAllPopups()
                reload()
                devMenu.notify("Popups reset. They show when you close the menu.")
            }
        }
    }

    private func popupSubtitle(_ popup: Popup) -> String {
        let seen = status.seenPopupIDs.contains(popup.id)
        switch popup.type {
        case .terms:
            return "Terms · \(seen ? "accepted" : "not accepted")"
        case .whatsNew:
            let label = popup.version.map { "What's New \($0)" } ?? "What's New"
            return "\(label) · \(seen ? "seen" : "unseen")"
        case .announcement:
            return "Announcement · preview"
        }
    }

    private static func icon(for popup: Popup) -> String {
        switch popup.type {
        case .terms: "doc.text.fill"
        case .whatsNew: "sparkles"
        case .announcement: "megaphone.fill"
        }
    }

    private static func tint(for popup: Popup) -> Color {
        switch popup.type {
        case .terms: .teal
        case .whatsNew: .pink
        case .announcement: .blue
        }
    }

    // MARK: Tutorials

    private var tutorialsGroup: some View {
        DevGroup(
            "Tutorials",
            footer: "Plays the tutorial over the app. Finishing it marks it complete."
        ) {
            ForEach(DevStateActions.tutorials) { tutorial in
                let display = TutorialDisplay.display(for: tutorial)
                let completed = status.completedTutorialIDs.contains(tutorial.id)
                DevActionRow(
                    icon: display.icon,
                    tint: display.tint,
                    title: display.title,
                    subtitle: "\(tutorial.steps.count) steps · \(completed ? "completed" : "not completed")"
                ) {
                    DevStateActions.playTutorial(tutorial)
                }
            }
        }
    }

    // MARK: Tips

    private var tipsGroup: some View {
        DevGroup(
            "Tips",
            footer: "Tips only appear when their gates allow. Ignore gates skips install age, cooldown and flare checks."
        ) {
            DevLinkRow(
                icon: "magnifyingglass",
                tint: .yellow,
                title: "Tip inspector",
                subtitle: "Eligibility and blocking reasons for every tip"
            ) {
                DevTipInspector()
            }

            DevToggleRow(
                icon: "bolt.fill",
                tint: .orange,
                title: "Ignore tip gates",
                subtitle: "Show the next eligible tip",
                isOn: $ignoreTipGates
            )

            DevActionRow(
                icon: "pin.slash.fill",
                tint: .pink,
                title: "Clear forced tip",
                subtitle: forcedTipID.isEmpty ? "Nothing forced" : "Forcing \(forcedTipID)"
            ) {
                DevStateActions.clearForcedTip()
                devMenu.notify("Forced tip cleared")
            }

            DevActionRow(
                icon: "arrow.counterclockwise",
                tint: .indigo,
                title: "Reset tip history",
                subtitle: status.tipHistoryCount == 0 ? "No history" : "\(status.tipHistoryCount) tips with history"
            ) {
                DevStateActions.resetTips()
                reload()
                devMenu.notify("Tip history cleared")
            }
        }
    }

    // MARK: Toasts

    private var toastsGroup: some View {
        DevGroup(
            "Toasts",
            footer: "Toasts appear above the app once the menu closes."
        ) {
            ForEach(DevSampleToast.allCases) { kind in
                let display = ToastDisplay.display(for: kind)
                DevActionRow(
                    icon: display.icon,
                    tint: display.tint,
                    title: display.title,
                    subtitle: display.subtitle
                ) {
                    DevStateActions.showSampleToast(kind)
                }
            }
        }
    }

    // MARK: Review prompt

    private var reviewGroup: some View {
        DevGroup(
            "Review prompt",
            footer: "StoreKit can silently skip prompts. Force calls StoreKit directly and ignores Clove's eligibility rules."
        ) {
            DevActionRow(
                icon: "star.fill",
                tint: .yellow,
                title: "Force review prompt now",
                subtitle: "Skips Clove's eligibility checks"
            ) {
                DevStateActions.forceReviewPrompt()
            }

            DevActionRow(
                icon: "arrow.counterclockwise",
                tint: .orange,
                title: "Reset review state",
                subtitle: "Clears prompt history and restarts the 7-day install wait"
            ) {
                DevStateActions.resetReviewPrompt()
                reload()
                devMenu.notify("Review state cleared")
            }

            DevActionRow(
                icon: "terminal.fill",
                tint: .gray,
                title: "Print eligibility to console",
                subtitle: "Each requirement, logged in Xcode"
            ) {
                DevStateActions.printReviewEligibility()
                devMenu.notify("Eligibility printed to the console", style: .info)
            }
        }
    }

    // MARK: Notifications

    private var notificationsGroup: some View {
        DevGroup(
            "Notifications",
            footer: "iOS hides banners while Clove is open, so background the app within 5 seconds to see the test."
        ) {
            DevValueRow(
                icon: "bell.badge.fill",
                tint: .red,
                title: "Pending",
                value: pendingNotifications.map { "\($0)" } ?? "…"
            )

            DevActionRow(
                icon: "bell.fill",
                tint: .red,
                title: "Send test notification in 5 s",
                subtitle: "Titled “Clove test notification”"
            ) {
                Task { await sendTestNotification() }
            }
        }
    }

    private func sendTestNotification() async {
        do {
            try await DevStateActions.scheduleTestNotification(after: 5)
            devMenu.notify("Scheduled. Background Clove within 5 s to see it.", style: .info)
        } catch {
            devMenu.notify(error.localizedDescription, style: .failure)
        }
        await refreshPendingCount()
    }
}

// MARK: - Display metadata

private struct TutorialDisplay {
    let title: String
    let icon: String
    let tint: Color

    private static let byID: [String: TutorialDisplay] = [
        Tutorials.TodayView.id: TutorialDisplay(title: "Today", icon: "sun.max.fill", tint: .orange),
        Tutorials.InsightsView.id: TutorialDisplay(title: "Insights", icon: "chart.bar.fill", tint: .blue),
        Tutorials.CalendarView.id: TutorialDisplay(title: "Calendar", icon: "calendar", tint: .green),
        Tutorials.SearchView.id: TutorialDisplay(title: "Search", icon: "magnifyingglass", tint: .purple)
    ]

    static func display(for tutorial: Tutorial) -> TutorialDisplay {
        byID[tutorial.id] ?? TutorialDisplay(title: tutorial.id, icon: "play.rectangle.fill", tint: .gray)
    }
}

private struct ToastDisplay {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String

    static func display(for kind: DevSampleToast) -> ToastDisplay {
        switch kind {
        case .success:
            ToastDisplay(icon: "checkmark.circle.fill", tint: CloveColors.success, title: "Success", subtitle: "Green card, with haptic")
        case .error:
            ToastDisplay(icon: "exclamationmark.triangle.fill", tint: CloveColors.error, title: "Error", subtitle: "Red card, stays 5 s")
        case .action:
            ToastDisplay(icon: "arrow.uturn.backward.circle.fill", tint: Theme.shared.accent, title: "With action", subtitle: "Undo button, then a follow-up toast")
        case .long:
            ToastDisplay(icon: "text.alignleft", tint: CloveColors.info, title: "Long message", subtitle: "Wraps to four lines, stays 6 s")
        }
    }
}

/// Wraps the tip inspector in the environment it needs. The dev sheet sits above the
/// tab UI, so `UserSettingsViewModel` isn't injected here by default.
private struct DevTipInspector: View {
    @State private var settings = UserSettingsViewModel()

    var body: some View {
        TipsDebugView()
            .environment(settings)
    }
}
#endif
