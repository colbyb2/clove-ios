import Foundation

/// The app's notion of "now" for questions about the calendar day: which day Today shows,
/// which days a History or Insights range ends on, and when a tip is considered shown.
///
/// Use it only where the code means "what day is it today". Timestamps stamped on records as
/// they are created, notification scheduling, and performance timing keep using `Date()`.
///
/// Release builds always return the real time. The developer override exists only in DEBUG.
enum AppClock {
    /// The current instant, shifted by the developer day offset in DEBUG builds.
    static var now: Date {
#if DEBUG
        let offset = dayOffset
        guard offset != 0 else { return Date() }
        return Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
#else
        Date()
#endif
    }

    /// Start of the day containing `now`.
    static func today(calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: now)
    }

    /// Same as `Calendar.isDateInToday(_:)`, but measured against `now`.
    static func isDateInToday(_ date: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(date, inSameDayAs: now)
    }

#if DEBUG
    /// UserDefaults key holding the whole-day offset. Missing or 0 means real time.
    static let overrideKey = "dev.clock.dayOffset"

    /// Whole days to shift the app clock. Positive moves into the future. 0 is real time.
    /// Read from `UserDefaults.standard` on every access, so there is no stale cache.
    static var dayOffset: Int {
        get { UserDefaults.standard.integer(forKey: overrideKey) }
        set {
            if newValue == 0 {
                UserDefaults.standard.removeObject(forKey: overrideKey)
            } else {
                UserDefaults.standard.set(newValue, forKey: overrideKey)
            }
        }
    }

    static var isOverridden: Bool { dayOffset != 0 }
#endif
}
