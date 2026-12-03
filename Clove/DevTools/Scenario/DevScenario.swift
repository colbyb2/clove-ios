#if DEBUG
import Foundation

// MARK: - Scenario contract
//
// `DevScenario` is the shared contract between the Data Lab UI (which edits it),
// the presets (which construct it), and `ScenarioEngine` (which turns it into data).
// It is a pure value: no database access, no randomness. The same scenario with the
// same seed must always produce identical data.
//
// Conventions:
// - "Day index" means days from the scenario's first day: 0 = first day, lengthDays-1 = last day.
// - Severity-style knobs are 0...1 where 0 = feels great and 1 = very unwell.
// - Mood and energy are "higher is better"; pain and symptom ratings are "higher is worse".

struct DevScenario: Codable, Equatable, Hashable {
    var name: String = "Custom"
    /// Change to get a different but equally realistic dataset from the same settings.
    var seed: UInt64 = 0xC10FE

    // MARK: Timeline
    /// Number of calendar days the scenario spans (7...730).
    var lengthDays: Int = 120
    /// 0 = the last scenario day is today. 30 = it ended 30 days ago (user stopped logging).
    var endsDaysAgo: Int = 0
    /// Probability that any given (non-gap) day has a log (0...1).
    var loggingRate: Double = 0.9
    /// Number of multi-day stretches (3–10 days each) with no logging at all.
    var gapCount: Int = 1
    /// How generated data is written.
    var writeMode: DevWriteMode = .replaceAll

    // MARK: Health shape
    /// Typical day severity (0 = great, 1 = very unwell).
    var baselineSeverity: Double = 0.4
    var trend: DevTrend = .stable
    /// Average number of flare episodes per 30 days (0...6).
    var flaresPerMonth: Double = 1.0
    /// Average flare length in days (1...14).
    var flareLengthDays: Int = 3
    /// How much worse a flare day is (0...1).
    var flareIntensity: Double = 0.6
    /// How much weekends differ from weekdays (0...1). Weekends are slightly better.
    var weeklyRhythm: Double = 0.3
    /// Day-to-day randomness (0...1). Low = smooth lines, high = jagged.
    var noise: Double = 0.35

    // MARK: What's tracked
    var tracking: DevTrackingOptions = .init()
    var symptoms: [DevSymptomSpec] = DevSymptomSpec.defaults
    var medications: [DevMedicationSpec] = DevMedicationSpec.defaults
    var foods: [DevFoodSpec] = DevFoodSpec.defaults
    var activities: [DevActivitySpec] = DevActivitySpec.defaults

    // MARK: Planted signals
    /// Cause → effect relationships baked into the data so correlations and findings have
    /// something real to detect.
    var relationships: [DevRelationship] = DevRelationship.defaults
}

enum DevWriteMode: String, Codable, CaseIterable, Identifiable {
    /// Delete all user data first (the restore table set minus `userSettings`: logs, entries,
    /// symptoms, meds, cycle, bowel movements, custom metrics, pacing plans, saved analyses).
    case replaceAll
    /// Keep existing data. Days in range that already have a log are left untouched;
    /// symptoms and medications are matched by name (case-insensitive) or created.
    case mergeKeepExisting

    var id: String { rawValue }
    var title: String {
        switch self {
        case .replaceAll: "Replace everything"
        case .mergeKeepExisting: "Fill in around existing data"
        }
    }
}

enum DevTrend: String, Codable, CaseIterable, Identifiable {
    case improving
    case stable
    case worsening
    /// Improves through the first ~60% of the timeline, then relapses.
    case relapsing

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Which parts of a day get generated. The engine also writes these into `UserSettings`
/// so the matching trackers are switched on in the app.
struct DevTrackingOptions: Codable, Equatable, Hashable {
    var mood = true
    var pain = true
    var energy = true
    var symptoms = true
    var medications = true
    var sleep = true
    var hydration = true
    var meals = true
    var activities = true
    var weather = true
    var notes = true
    var flareToggle = true
    var bowelMovements = false
    var cycle = false
}

struct DevSymptomSpec: Codable, Equatable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    /// Yes/no symptom instead of a 0–10 rating.
    var isBinary: Bool = false
    /// How bad this symptom usually is, relative to overall severity (0...1).
    var baseline: Double = 0.4
    /// How strongly flares worsen this symptom (0...1).
    var flareSensitivity: Double = 0.6

    static let defaults: [DevSymptomSpec] = [
        DevSymptomSpec(name: "Fatigue", baseline: 0.5, flareSensitivity: 0.7),
        DevSymptomSpec(name: "Headache", baseline: 0.3, flareSensitivity: 0.5),
        DevSymptomSpec(name: "Joint Pain", baseline: 0.45, flareSensitivity: 0.8),
        DevSymptomSpec(name: "Nausea", isBinary: true, baseline: 0.15, flareSensitivity: 0.4),
    ]
}

struct DevMedicationSpec: Codable, Equatable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var dosage: String = ""
    var isAsNeeded: Bool = false
    /// Day index the medication starts (0 = from the beginning).
    var startDay: Int = 0
    /// Day index the medication stops; nil = still taking it at the end.
    var stopDay: Int? = nil
    /// Probability a scheduled dose is taken on a logged day (0...1). For as-needed meds,
    /// this is the chance it's taken on a bad day.
    var adherence: Double = 0.9

    static let defaults: [DevMedicationSpec] = [
        DevMedicationSpec(name: "Low Dose Naltrexone", dosage: "4.5 mg", startDay: 30, adherence: 0.92),
        DevMedicationSpec(name: "Vitamin D", dosage: "2000 IU", adherence: 0.8),
        DevMedicationSpec(name: "Ibuprofen", dosage: "400 mg", isAsNeeded: true, adherence: 0.7),
    ]
}

struct DevFoodSpec: Codable, Equatable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var category: MealCategory
    /// Probability it's eaten on a logged day (0...1).
    var frequency: Double

    static let defaults: [DevFoodSpec] = [
        DevFoodSpec(name: "Oatmeal", category: .breakfast, frequency: 0.5),
        DevFoodSpec(name: "Eggs", category: .breakfast, frequency: 0.35),
        DevFoodSpec(name: "Salad", category: .lunch, frequency: 0.4),
        DevFoodSpec(name: "Sandwich", category: .lunch, frequency: 0.35),
        DevFoodSpec(name: "Salmon", category: .dinner, frequency: 0.25),
        DevFoodSpec(name: "Pasta", category: .dinner, frequency: 0.3),
        DevFoodSpec(name: "Pizza", category: .dinner, frequency: 0.15),
        DevFoodSpec(name: "Chocolate", category: .snack, frequency: 0.25),
        DevFoodSpec(name: "Coffee", category: .beverage, frequency: 0.7),
        DevFoodSpec(name: "Wine", category: .beverage, frequency: 0.15),
    ]
}

struct DevActivitySpec: Codable, Equatable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var category: ActivityCategory
    var intensity: ActivityIntensity
    /// Probability it happens on a logged day (0...1). Scaled down on bad days by the engine.
    var frequency: Double

    static let defaults: [DevActivitySpec] = [
        DevActivitySpec(name: "Walking", category: .exercise, intensity: .low, frequency: 0.55),
        DevActivitySpec(name: "Yoga", category: .wellness, intensity: .low, frequency: 0.25),
        DevActivitySpec(name: "Running", category: .exercise, intensity: .high, frequency: 0.12),
        DevActivitySpec(name: "Meditation", category: .wellness, intensity: .low, frequency: 0.3),
        DevActivitySpec(name: "Dinner with friends", category: .social, intensity: .medium, frequency: 0.12),
        DevActivitySpec(name: "Cleaning", category: .chores, intensity: .medium, frequency: 0.2),
        DevActivitySpec(name: "Nap", category: .rest, intensity: .low, frequency: 0.2),
    ]
}

/// A measurable thing in a day that can drive, or be driven by, another.
enum DevSignal: Codable, Hashable {
    case mood
    case pain
    case energy
    case sleepHours
    case hydration
    case flare
    case symptom(String)     // DevSymptomSpec.name
    case medication(String)  // DevMedicationSpec.name — "taken that day"
    case food(String)        // DevFoodSpec.name — "eaten that day"
    case activity(String)    // DevActivitySpec.name — "done that day"

    var label: String {
        switch self {
        case .mood: "Mood"
        case .pain: "Pain"
        case .energy: "Energy"
        case .sleepHours: "Sleep"
        case .hydration: "Hydration"
        case .flare: "Flare"
        case .symptom(let name), .medication(let name), .food(let name), .activity(let name): name
        }
    }

    /// Signals the engine can push around. Medications, foods and activities are
    /// choices the simulated person makes, so they can only be drivers.
    var canBeTarget: Bool {
        switch self {
        case .medication, .food, .activity: false
        default: true
        }
    }
}

/// "When `driver` is high/present, `target` moves by `effect`, `lagDays` later."
struct DevRelationship: Codable, Equatable, Hashable, Identifiable {
    var id = UUID()
    var driver: DevSignal
    var target: DevSignal
    /// -1...1. Positive raises the target's value (more pain, better mood); negative lowers it.
    /// 1.0 ≈ a 3-point swing on a 0–10 scale. Should be strong enough at |0.5| for the
    /// app's correlation analysis to find it over a 90-day scenario.
    var effect: Double
    /// 0 = same day, 1 = next day, etc. (0...7)
    var lagDays: Int = 0
    /// Days for the effect to ramp from 0 to full strength after the driver first appears
    /// (useful for medications that take weeks to work). 0 = immediate.
    var onsetDays: Int = 0

    var summary: String {
        let direction = effect >= 0 ? "raises" : "lowers"
        let lag = lagDays == 0 ? "same day" : (lagDays == 1 ? "next day" : "\(lagDays) days later")
        return "\(driver.label) \(direction) \(target.label) (\(lag))"
    }

    static let defaults: [DevRelationship] = [
        DevRelationship(driver: .sleepHours, target: .pain, effect: -0.6, lagDays: 1),
        DevRelationship(driver: .medication("Low Dose Naltrexone"), target: .symptom("Fatigue"), effect: -0.6, onsetDays: 21),
        DevRelationship(driver: .food("Wine"), target: .symptom("Headache"), effect: 0.7, lagDays: 1),
        DevRelationship(driver: .activity("Walking"), target: .mood, effect: 0.4),
        DevRelationship(driver: .hydration, target: .energy, effect: 0.35),
    ]
}

extension DevScenario {
    static let `default` = DevScenario()

    /// First and last calendar day (start of day) of the scenario.
    func dateRange(calendar: Calendar = .current, today: Date = AppClock.now) -> ClosedRange<Date> {
        let todayStart = calendar.startOfDay(for: today)
        let end = calendar.date(byAdding: .day, value: -max(0, endsDaysAgo), to: todayStart) ?? todayStart
        let start = calendar.date(byAdding: .day, value: -(max(1, lengthDays) - 1), to: end) ?? end
        return start...end
    }
}
#endif
