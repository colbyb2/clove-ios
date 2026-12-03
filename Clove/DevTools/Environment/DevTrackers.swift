#if DEBUG
import SwiftUI

/// The `UserSettings` tracking fields, shown as toggles. Saves go through `UserSettingsRepo`
/// exactly like `UserSettingsViewModel.save`, so analytics revisions bump the same way.
struct DevTrackersSection: View {
    @State private var settings: UserSettings = .default

    private var trackers: [DevTracker] {
        [
            DevTracker(title: "Mood", icon: "face.smiling", tint: .blue, keyPath: \.trackMood),
            DevTracker(title: "Pain", icon: "bandage", tint: .red, keyPath: \.trackPain),
            DevTracker(title: "Energy", icon: "bolt.fill", tint: .yellow, keyPath: \.trackEnergy),
            DevTracker(title: "Hydration", icon: "drop.fill", tint: .blue, keyPath: \.trackHydration),
            DevTracker(title: "Sleep", icon: "bed.double.fill", tint: .indigo, keyPath: \.trackSleep),
            DevTracker(title: "Symptoms", icon: "stethoscope", tint: .orange, keyPath: \.trackSymptoms),
            DevTracker(title: "Meals", icon: "fork.knife", tint: .green, keyPath: \.trackMeals),
            DevTracker(title: "Activities", icon: "figure.run", tint: .cyan, keyPath: \.trackActivities),
            DevTracker(title: "Medications", icon: "pills.fill", tint: .purple, keyPath: \.trackMeds),
            DevTracker(title: "Weather", icon: "cloud.sun", tint: .mint, keyPath: \.trackWeather),
            DevTracker(title: "Bowel movements", icon: "toilet", tint: Color(hex: "9b6230"), keyPath: \.trackBowelMovements),
            DevTracker(title: "Cycle", icon: "drop.fill", tint: Color(hex: "ff6b9d"), keyPath: \.trackCycle),
            DevTracker(title: "Custom tracking", icon: "slider.horizontal.3", tint: .purple, keyPath: \.trackCustomMetrics),
            DevTracker(title: "Notes", icon: "note.text", tint: .indigo, keyPath: \.trackNotes),
            DevTracker(title: "Flare day", icon: "exclamationmark.triangle", tint: .pink, keyPath: \.showFlareToggle),
        ]
    }

    var body: some View {
        DevGroup("Trackers", footer: "Same saved settings as What to Track. Each change saves immediately and reloads the app.") {
            ForEach(trackers) { tracker in
                DevToggleRow(
                    icon: tracker.icon,
                    tint: tracker.tint,
                    title: tracker.title,
                    isOn: binding(for: tracker.keyPath)
                )
            }
            DevActionRow(icon: "checkmark.circle.fill", tint: .green, title: "Enable all trackers") {
                setAll(true)
            }
            DevActionRow(icon: "xmark.circle.fill", tint: .red, title: "Disable all trackers", isDestructive: true,
                         confirm: "Turn off every tracker? Your logged data is kept.") {
                setAll(false)
            }
        }
        .onAppear(perform: reload)
    }

    // MARK: Data

    private func reload() {
        settings = UserSettingsRepo.shared.getSettings() ?? .default
    }

    private func binding(for keyPath: WritableKeyPath<UserSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { newValue in
                var updated = settings
                updated[keyPath: keyPath] = newValue
                save(updated)
            }
        )
    }

    private func setAll(_ value: Bool) {
        var updated = settings
        for tracker in trackers {
            updated[keyPath: tracker.keyPath] = value
        }
        save(updated)
    }

    private func save(_ updated: UserSettings) {
        guard UserSettingsRepo.shared.saveSettings(updated) else {
            DevMenu.shared.notify("Couldn't save trackers", style: .failure)
            reload()
            return
        }
        settings = updated
        DevMenu.shared.reloadApp()
    }
}

private struct DevTracker: Identifiable {
    let title: String
    let icon: String
    let tint: Color
    let keyPath: WritableKeyPath<UserSettings, Bool>

    var id: String { title }
}
#endif
