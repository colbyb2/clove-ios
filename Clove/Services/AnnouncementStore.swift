import Foundation

/// A stable ID represents one announcement. Keep it unchanged when editing copy.
struct Announcement: Identifiable {
    let id: String
    let icon: String
    let title: String
    let message: String
    var existingUsersOnly = false
    var audience: (UserSettings) -> Bool = { _ in true }

    var popup: Popup {
        Popup(id: id, type: .announcement, icon: icon, title: title, message: message)
    }
}

struct AnnouncementStore {
    let defaults: UserDefaults

    /// Snapshot eligibility once, even for excluded users.
    func evaluate(_ announcements: [Announcement], settings: UserSettings, isExistingUser: Bool) -> [Popup] {
        announcements.compactMap { announcement in
            let key = "announcement.evaluated.\(announcement.id)"
            guard !defaults.bool(forKey: key) else { return nil }
            defaults.set(true, forKey: key)
            guard !announcement.existingUsersOnly || isExistingUser,
                  announcement.audience(settings) else { return nil }
            return announcement.popup
        }
    }
}
