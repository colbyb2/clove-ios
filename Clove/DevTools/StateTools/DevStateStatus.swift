#if DEBUG
import Foundation

/// Read-only snapshot of the flags the Onboarding & State and Popups & Tips screens display.
@MainActor
struct DevStateStatus {
    var onboardingComplete: Bool
    var seenPopupIDs: Set<String>
    var completedTutorialIDs: Set<String>
    var tipHistoryCount: Int
    var reviewPromptCount: Int
    var lastReviewPrompt: Date?
    var installDate: Date?
    var versionUpdateDate: Date?
    var appVersion: String
    var build: String

    static func load(defaults: UserDefaults = .standard) -> DevStateStatus {
        let info = Bundle.main.infoDictionary
        return DevStateStatus(
            onboardingComplete: defaults.bool(forKey: Constants.ONBOARDING_FLAG),
            seenPopupIDs: Set(Popups.all.map(\.id).filter { defaults.bool(forKey: $0) }),
            // Tutorial.complete() stores `true` under the tutorial's id.
            completedTutorialIDs: Set(DevStateActions.tutorials.map(\.id).filter { defaults.bool(forKey: $0) }),
            tipHistoryCount: TipStore(defaults: defaults).states.count,
            reviewPromptCount: defaults.integer(forKey: Constants.RATING_PROMPT_COUNT_THIS_YEAR),
            lastReviewPrompt: defaults.object(forKey: Constants.LAST_RATING_PROMPT_DATE) as? Date,
            installDate: defaults.object(forKey: Constants.APP_INSTALL_DATE) as? Date,
            versionUpdateDate: defaults.object(forKey: Constants.VERSION_UPDATE_DATE) as? Date,
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "?",
            build: info?["CFBundleVersion"] as? String ?? "?"
        )
    }

    // MARK: Derived values

    var termsAccepted: Bool {
        let terms = Popups.all.filter { $0.type == .terms }
        return !terms.isEmpty && terms.allSatisfy { seenPopupIDs.contains($0.id) }
    }

    var whatsNewSeen: Int { WhatsNewContent.allWhatsNewPopups.filter { seenPopupIDs.contains($0.id) }.count }
    var whatsNewTotal: Int { WhatsNewContent.allWhatsNewPopups.count }
    var tutorialsCompleted: Int { completedTutorialIDs.count }
    var tutorialsTotal: Int { DevStateActions.tutorials.count }

    var appVersionLabel: String { "\(appVersion) (\(build))" }

    /// e.g. "2 this year · last May 3, 2026", or "Never prompted".
    var reviewPromptLabel: String {
        guard reviewPromptCount > 0 || lastReviewPrompt != nil else { return "Never prompted" }
        var parts = ["\(reviewPromptCount) this year"]
        if let lastReviewPrompt {
            parts.append("last \(Self.dateLabel(lastReviewPrompt))")
        }
        return parts.joined(separator: " · ")
    }

    static func dateLabel(_ date: Date?) -> String {
        guard let date else { return "Never" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
#endif
