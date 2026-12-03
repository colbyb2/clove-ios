#if DEBUG
import Foundation

/// A named scenario saved from the Data Lab's "..." menu.
struct DevSavedScenario: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let scenario: DevScenario
}

/// Persistence for the Data Lab: the last-edited scenario, and named saved scenarios.
///
/// Keys are under `dev.`, which factory reset preserves. Decoding failures fall back to
/// `.default` (last scenario) or an empty library (saved scenarios) instead of throwing.
enum DevScenarioStore {
    static let lastScenarioKey = "dev.dataLab.lastScenario"
    static let savedScenariosKey = "dev.dataLab.savedScenarios"

    // MARK: Last scenario

    static func loadLast(defaults: UserDefaults = .standard) -> DevScenario {
        guard let data = defaults.data(forKey: lastScenarioKey),
              let scenario = try? JSONDecoder().decode(DevScenario.self, from: data)
        else { return .default }
        return normalized(scenario)
    }

    static func saveLast(_ scenario: DevScenario, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(scenario) else { return }
        defaults.set(data, forKey: lastScenarioKey)
    }

    // MARK: Saved scenarios

    /// All saved scenarios, sorted by name.
    static func savedScenarios(defaults: UserDefaults = .standard) -> [DevSavedScenario] {
        readSaved(defaults)
            .map { DevSavedScenario(name: $0.key, scenario: normalized($0.value)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Saves a copy of `scenario` under `name`, replacing any scenario with the same name.
    /// Returns `false` (and saves nothing) when the trimmed name is empty.
    @discardableResult
    static func save(_ scenario: DevScenario, as name: String, defaults: UserDefaults = .standard) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        var saved = readSaved(defaults)
        var copy = scenario
        copy.name = trimmed
        saved[trimmed] = copy
        writeSaved(saved, defaults: defaults)
        return true
    }

    static func delete(named name: String, defaults: UserDefaults = .standard) {
        var saved = readSaved(defaults)
        saved[name] = nil
        writeSaved(saved, defaults: defaults)
    }

    // MARK: Helpers

    /// Pretty-printed JSON with sorted keys, for pasting into bug reports or other tools.
    static func json(_ scenario: DevScenario) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(scenario) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Clamps every value to the range the editor and engine expect. Used on load so a
    /// hand-edited or older blob can't put a stepper or slider out of range.
    static func normalized(_ input: DevScenario) -> DevScenario {
        var s = input
        s.lengthDays = clamp(s.lengthDays, 7...730)
        s.endsDaysAgo = clamp(s.endsDaysAgo, 0...365)
        s.loggingRate = unit(s.loggingRate)
        s.gapCount = clamp(s.gapCount, 0...12)
        s.baselineSeverity = unit(s.baselineSeverity)
        s.flaresPerMonth = clamp(s.flaresPerMonth, 0...6)
        s.flareLengthDays = clamp(s.flareLengthDays, 1...14)
        s.flareIntensity = unit(s.flareIntensity)
        s.weeklyRhythm = unit(s.weeklyRhythm)
        s.noise = unit(s.noise)

        s.symptoms = s.symptoms.map { symptom in
            var symptom = symptom
            symptom.baseline = unit(symptom.baseline)
            symptom.flareSensitivity = unit(symptom.flareSensitivity)
            return symptom
        }

        let lastDay = s.lengthDays - 1
        s.medications = s.medications.map { medication in
            var medication = medication
            medication.startDay = clamp(medication.startDay, 0...lastDay)
            if let stop = medication.stopDay {
                let low = medication.startDay + 1
                medication.stopDay = low <= lastDay ? clamp(stop, low...lastDay) : nil
            }
            medication.adherence = unit(medication.adherence)
            return medication
        }

        s.foods = s.foods.map { food in
            var food = food
            food.frequency = unit(food.frequency)
            return food
        }

        s.activities = s.activities.map { activity in
            var activity = activity
            activity.frequency = unit(activity.frequency)
            return activity
        }

        s.relationships = s.relationships.map { relationship in
            var relationship = relationship
            relationship.effect = clamp(relationship.effect, -1...1)
            relationship.lagDays = clamp(relationship.lagDays, 0...7)
            relationship.onsetDays = clamp(relationship.onsetDays, 0...60)
            return relationship
        }
        return s
    }

    private static func readSaved(_ defaults: UserDefaults) -> [String: DevScenario] {
        guard let data = defaults.data(forKey: savedScenariosKey),
              let saved = try? JSONDecoder().decode([String: DevScenario].self, from: data)
        else { return [:] }
        return saved
    }

    private static func writeSaved(_ saved: [String: DevScenario], defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: savedScenariosKey)
    }

    private static func unit(_ value: Double) -> Double {
        value.isNaN ? 0 : min(max(value, 0), 1)
    }

    private static func clamp<T: Comparable>(_ value: T, _ range: ClosedRange<T>) -> T {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
#endif
