#if DEBUG
import SwiftUI

/// "Onboarding & State": replay setup, clear one-time flags, and wipe data.
struct DevStateToolsView: View {
    @Environment(DevMenu.self) private var devMenu
    @State private var status = DevStateStatus.load()

    var body: some View {
        DevScreen("Onboarding & State") {
            onboardingGroup
            resetFlagsGroup
            launchInfoGroup
            dangerGroup
        }
        .onAppear(perform: reload)
        .onChange(of: devMenu.reloadToken) { _, _ in reload() }
    }

    private func reload() {
        status = DevStateStatus.load()
    }

    /// Runs a synchronous action, refreshes the status rows, and shows a banner.
    private func perform(_ message: String, _ action: () -> Void) {
        action()
        reload()
        devMenu.notify(message)
    }

    // MARK: Onboarding

    private var onboardingGroup: some View {
        DevGroup(
            "Onboarding",
            footer: "Replay keeps your logs. Re-adding a symptom you already track creates a duplicate. Medications are untouched."
        ) {
            DevActionRow(
                icon: "arrow.uturn.backward",
                tint: .orange,
                title: "Replay onboarding",
                subtitle: "Keeps logs · module settings reset to recommended"
            ) {
                DevStateActions.replayOnboarding()
            }

            DevActionRow(
                icon: "sparkles",
                tint: .pink,
                title: "Fresh install",
                subtitle: "Erase everything and start over",
                isDestructive: true,
                confirm: "Erase all data and settings? Clove will return to onboarding, like a new install."
            ) {
                devMenu.run("Resetting to a fresh install…") {
                    try DevStateActions.factoryReset()
                    return "Fresh install ready"
                }
            }
        }
    }

    // MARK: Reset flags

    private var resetFlagsGroup: some View {
        DevGroup(
            "Reset flags",
            footer: "Clears one-time flags so the next check shows them again."
        ) {
            DevActionRow(
                icon: "sparkles.rectangle.stack",
                tint: .blue,
                title: "What's New popups",
                subtitle: "\(status.whatsNewSeen) of \(status.whatsNewTotal) seen"
            ) {
                perform("What's New reset. It shows when you close the menu.") {
                    DevStateActions.resetWhatsNew()
                }
            }

            DevActionRow(
                icon: "doc.text",
                tint: .teal,
                title: "Terms acceptance",
                subtitle: status.termsAccepted ? "Accepted" : "Not accepted"
            ) {
                perform("Terms acceptance cleared") {
                    DevStateActions.resetTerms()
                }
            }

            DevActionRow(
                icon: "play.rectangle.fill",
                tint: .indigo,
                title: "Tutorials",
                subtitle: "\(status.tutorialsCompleted) of \(status.tutorialsTotal) completed"
            ) {
                perform("Tutorials reset. Each plays on its next visit.") {
                    DevStateActions.resetAllTutorials()
                }
            }

            DevActionRow(
                icon: "lightbulb.fill",
                tint: .yellow,
                title: "Tips",
                subtitle: status.tipHistoryCount == 0 ? "No history" : "\(status.tipHistoryCount) tips with history"
            ) {
                perform("Tip history cleared") {
                    DevStateActions.resetTips()
                }
            }

            DevActionRow(
                icon: "star.fill",
                tint: .orange,
                title: "Review prompt",
                subtitle: status.reviewPromptLabel
            ) {
                perform("Review state cleared. The 7-day install wait restarts.") {
                    DevStateActions.resetReviewPrompt()
                }
            }
        }
    }

    // MARK: Launch info

    private var launchInfoGroup: some View {
        DevGroup("Launch info") {
            DevValueRow(
                icon: "flag.fill",
                tint: .gray,
                title: "Onboarding complete",
                value: status.onboardingComplete ? "Yes" : "No"
            )
            DevValueRow(
                icon: "calendar",
                tint: .blue,
                title: "Installed",
                value: DevStateStatus.dateLabel(status.installDate)
            )
            DevValueRow(
                icon: "arrow.up.circle.fill",
                tint: .green,
                title: "Last version update",
                value: DevStateStatus.dateLabel(status.versionUpdateDate)
            )
            DevValueRow(
                icon: "star.bubble.fill",
                tint: .orange,
                title: "Review prompts",
                value: status.reviewPromptLabel
            )
            DevValueRow(
                icon: "number",
                tint: .indigo,
                title: "Version",
                value: status.appVersionLabel
            )
        }
    }

    // MARK: Danger zone

    private var dangerGroup: some View {
        DevGroup(
            "Danger zone",
            footer: "These run immediately and can't be undone."
        ) {
            DevActionRow(
                icon: "trash.fill",
                tint: .red,
                title: "Erase all data (keep settings)",
                subtitle: "Deletes logs, meals, activities, cycles, medication history and saved insights. Keeps settings and your symptom and medication lists.",
                isDestructive: true,
                confirm: "Erase all logged data? Settings and your symptom and medication lists are kept."
            ) {
                devMenu.run("Erasing logged data…") {
                    try DevStateActions.eraseLoggedData()
                    return "Logged data erased. Settings kept."
                }
            }

            DevActionRow(
                icon: "exclamationmark.triangle.fill",
                tint: .red,
                title: "Factory reset",
                subtitle: "Delete everything and return to onboarding",
                isDestructive: true,
                confirm: "Factory reset? This deletes all data and settings and returns Clove to onboarding."
            ) {
                devMenu.run("Resetting to a fresh install…") {
                    try DevStateActions.factoryReset()
                    return "Fresh install ready"
                }
            }
        }
    }
}
#endif
