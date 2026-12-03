#if DEBUG
import SwiftUI

/// "Time & Flags": pretend what day it is, flip feature flags, and toggle trackers.
/// Every change reloads the app so each screen re-reads the database and the new state.
struct DevEnvironmentView: View {
    var body: some View {
        DevScreen("Time & Flags") {
            DevTimeCard()
            DevFlagsSections()
            DevTrackersSection()
            DevRolloutSection()
        }
    }
}

// MARK: - Time

/// Shows the effective date and lets the developer shift the app clock by whole days.
private struct DevTimeCard: View {
    /// Observing the key re-renders the card whenever the offset changes elsewhere.
    @AppStorage(AppClock.overrideKey) private var dayOffset = 0

    private static let quickShifts = [-30, -7, -1, 1, 7, 30]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DevCard {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Pretend clock", systemImage: "clock.arrow.2.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CloveColors.secondaryText)
                    Text("Today is \(Self.dayLabel(AppClock.now))")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(CloveColors.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    if AppClock.isOverridden {
                        Text("(real: \(Self.dayLabel(Date())))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(DevStyle.accent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                DatePicker(
                    "Pretend today is",
                    selection: pickerBinding,
                    in: pickerRange,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .tint(DevStyle.accent)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.quickShifts, id: \.self) { days in
                        Button { shift(by: days) } label: {
                            DevChip(title: Self.shiftTitle(days), tint: DevStyle.accent)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(days > 0 ? "Forward \(abs(days)) days" : "Back \(abs(days)) days")
                    }
                    Button(action: reset) {
                        DevChip(title: "Reset", icon: "arrow.uturn.backward", tint: .orange, isSelected: AppClock.isOverridden)
                    }
                    .buttonStyle(.plain)
                    .disabled(!AppClock.isOverridden)
                }
                .padding(.horizontal, 4)
            }
            .scrollClipDisabled()

            Text("Entries you save are still stamped with the real time. The pretend clock only changes which day the app treats as today, and which ranges end today.")
                .font(.caption)
                .foregroundStyle(CloveColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    // MARK: Picker

    private var pickerRange: ClosedRange<Date> {
        let now = Date()
        let calendar = Calendar.current
        let lower = calendar.date(byAdding: .year, value: -3, to: now) ?? now
        let upper = calendar.date(byAdding: .year, value: 1, to: now) ?? now
        return lower...upper
    }

    /// Reads the effective date and writes back the whole-day offset it implies.
    private var pickerBinding: Binding<Date> {
        Binding(
            get: { AppClock.now },
            set: { picked in
                let calendar = Calendar.current
                let days = calendar.dateComponents(
                    [.day],
                    from: calendar.startOfDay(for: Date()),
                    to: calendar.startOfDay(for: picked)
                ).day ?? 0
                AppClock.dayOffset = days
                apply(message: "Pretending today is \(Self.dayLabel(AppClock.now))")
            }
        )
    }

    // MARK: Actions

    private func shift(by days: Int) {
        AppClock.dayOffset = AppClock.dayOffset + days
        apply(message: "Pretending today is \(Self.dayLabel(AppClock.now))")
    }

    private func reset() {
        AppClock.dayOffset = 0
        apply(message: "Back to real time")
    }

    private func apply(message: String) {
        DevMenu.shared.reloadApp()
        DevMenu.shared.notify(message, style: .info)
    }

    // MARK: Formatting

    private static func dayLabel(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private static func shiftTitle(_ days: Int) -> String {
        days > 0 ? "+\(days)d" : "\u{2212}\(abs(days))d"
    }
}
#endif
