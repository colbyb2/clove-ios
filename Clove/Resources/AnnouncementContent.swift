import Foundation

enum AnnouncementContent {
    // Add a stable ID and omit audience for all users, or supply a
    // predicate for a feature or combination of settings. Remove retired notices.
    static let all: [Announcement] = [
        Announcement(
            id: "medication-past-day-fix-1-8",
            icon: "pills.fill",
            title: "Medication logging, fixed",
            message: """
            In version 1.8, we accidentally introduced a bug that prevented you from adding medications to past days. The medication list could appear empty when you tried to log an earlier date.

            This is now fixed. You can add medications to past days again.

            We're sorry for the inconvenience, and thank you for your patience.
            """,
            existingUsersOnly: true,
            audience: { $0.trackMeds }
        )
    ]
}
