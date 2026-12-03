#if DEBUG
import Foundation

// MARK: - Pure scenario simulation
//
// Turns a `DevScenario` into `[SimulatedDay]`. Nothing here touches the database, so
// `ScenarioEngine.preview` and `ScenarioEngine.apply` share one code path and agree exactly.
//
// Randomness: every concern draws from its own stream (see `ScenarioStream`), and every stream
// consumes a fixed number of draws per day regardless of outcome. A stream's position therefore
// depends only on the day index, so adding a food or toggling a tracker cannot shift the draws
// used by flares, sleep, pain, or anything else.
//
// The simulation always models the simulated person in full. Tracking toggles only decide what
// gets written or previewed, not what the person "experiences".

// MARK: Value types

struct SimulatedSymptom: Equatable {
    let specIndex: Int
    let name: String
    let isBinary: Bool
    /// 0–10 before rounding. Unused for binary symptoms.
    var value: Double
    /// Uniform draw that decides binary presence. Kept so relationships can shift the probability.
    let presenceRoll: Double
    /// Binary presence probability (0...1), before relationships shift it.
    var presenceProbability: Double

    var isPresent: Bool { presenceRoll < min(1, max(0, presenceProbability)) }

    /// The integer the writer stores: 0–10 for rating symptoms, 10 / 0 for yes / no
    /// (matching `TodayBinarySymptomInput`).
    var rating: Int {
        isBinary ? (isPresent ? 10 : 0) : ScenarioMath.rating(value)
    }
}

struct SimulatedDose: Equatable {
    let specIndex: Int
    let name: String
    let dosage: String
    let isAsNeeded: Bool
    let wasTaken: Bool
}

struct SimulatedFood: Equatable {
    let specIndex: Int
    let name: String
    let category: MealCategory
    let minuteOfDay: Int
}

struct SimulatedActivity: Equatable {
    let specIndex: Int
    let name: String
    let category: ActivityCategory
    let intensity: ActivityIntensity
    let durationMinutes: Int
    let minuteOfDay: Int
}

struct SimulatedBowelMovement: Equatable {
    /// Bristol stool type, 1...7.
    let bristolType: Int
    let minuteOfDay: Int
}

/// One simulated calendar day. Values are pre-rounding unless a property says otherwise.
struct SimulatedDay: Equatable {
    let index: Int
    let date: Date
    let dayKey: String
    /// Calendar weekday: 1 = Sunday … 7 = Saturday.
    let weekday: Int
    /// False on days the simulated person skipped logging. Values are still filled.
    let logged: Bool
    /// True inside a planned logging gap (a stretch with no logging at all).
    let inGap: Bool
    let isFlare: Bool
    /// Latent severity, 0...1.
    let severity: Double
    /// 0–10 scales, pre-rounding.
    var mood: Double
    var pain: Double
    var energy: Double
    var symptoms: [SimulatedSymptom]
    /// Hours of sleep. Clamped to 4...10.
    var sleepHours: Double
    /// Minute of day the bedtime falls on the previous evening (1365 = 22:45).
    let bedtimeMinuteOfDay: Int
    /// Canonical ounces, the unit production stores in `DailyLog.waterIntake`.
    var hydrationOunces: Double
    var foods: [SimulatedFood]
    var activities: [SimulatedActivity]
    /// Every scheduled (non as-needed) medication active on this day, taken or not.
    var scheduledMedications: [SimulatedDose]
    /// As-needed medications taken on this day. Empty unless taken.
    var asNeededMedications: [SimulatedDose]
    var bowelMovements: [SimulatedBowelMovement]
    /// Flow on bleeding days, nil otherwise.
    let cycleFlow: FlowLevel?
    let isCycleStart: Bool
    let weather: String
    var note: String?

    /// Whether a medication (scheduled or as-needed) was taken on this day.
    func tookMedication(specIndex: Int) -> Bool {
        scheduledMedications.contains { $0.specIndex == specIndex && $0.wasTaken }
            || asNeededMedications.contains { $0.specIndex == specIndex && $0.wasTaken }
    }
}

extension SimulatedDay {
    /// Stored integer ratings, matching `TodayViewModel.rating(from:)`.
    var moodRating: Int { ScenarioMath.rating(mood) }
    var painRating: Int { ScenarioMath.rating(pain) }
    var energyRating: Int { ScenarioMath.rating(energy) }

    /// Stored in `DailyLog.waterIntake`. Production caps the total at 512 oz.
    var waterOunces: Int { min(512, max(0, Int(hydrationOunces.rounded()))) }

    /// Sleep length in whole minutes, as `SleepPeriod` stores it.
    var sleepMinutes: Int { Int((sleepHours * 60).rounded()) }
}

enum ScenarioMath {
    /// Same rounding and clamping production applies to 0–10 ratings.
    static func rating(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return min(10, max(0, Int(value.rounded())))
    }

    static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(upper, max(lower, value))
    }
}

// MARK: - Simulation

enum ScenarioSimulation {
    struct Output {
        var days: [SimulatedDay]
        /// Relationships whose driver and target both resolve to specs, in list order.
        var appliedRelationships: [DevRelationship]
    }

    /// Resolved reference to a signal, using spec indices rather than names.
    enum SignalRef: Equatable {
        case mood
        case pain
        case energy
        case sleep
        case hydration
        case flare
        case symptom(index: Int, isBinary: Bool)
        case medication(index: Int)
        case food(index: Int)
        case activity(index: Int)
    }

    static func run(_ scenario: DevScenario, calendar: Calendar = .current, today: Date = Date()) -> Output {
        let seed = scenario.seed
        let count = max(1, scenario.lengthDays)
        let range = scenario.dateRange(calendar: calendar, today: today)

        var dates: [Date] = []
        dates.reserveCapacity(count)
        for offset in 0..<count {
            dates.append(calendar.date(byAdding: .day, value: offset, to: range.lowerBound) ?? range.lowerBound)
        }
        let dayKeys = dates.map { LocalDayKey.make(for: $0, calendar: calendar) }

        // Stream-level planning that needs the whole timeline up front.
        var gapRNG = ScenarioStream.make(seed: seed, "gaps")
        let gaps = planGaps(count: count, gapCount: max(0, min(10, scenario.gapCount)), rng: &gapRNG)
        var cycleRNG = ScenarioStream.make(seed: seed, "cycle")
        let cycles = planCycles(count: count, rng: &cycleRNG)

        // Relationships are resolved once. Flare-target relationships are applied inside the day
        // loop because they shift tomorrow's flare odds, so they need earlier days first.
        var applicable: [(relationship: DevRelationship, driver: SignalRef, target: SignalRef)] = []
        for relationship in scenario.relationships {
            guard let driver = resolve(relationship.driver, in: scenario),
                  relationship.target.canBeTarget,
                  let target = resolve(relationship.target, in: scenario) else { continue }
            applicable.append((relationship, driver, target))
        }
        var flareDrivers: [(ref: SignalRef, effect: Double, lag: Int)] = []
        for item in applicable where item.target == .flare {
            flareDrivers.append((item.driver, item.relationship.effect, clampLag(item.relationship.lagDays)))
        }

        // Independent streams, one per concern and per named entity.
        var flareRNG = ScenarioStream.make(seed: seed, "flare")
        var noiseRNG = ScenarioStream.make(seed: seed, "noise")
        var sleepRNG = ScenarioStream.make(seed: seed, "sleep")
        var hydrationRNG = ScenarioStream.make(seed: seed, "hydration")
        var moodRNG = ScenarioStream.make(seed: seed, "mood")
        var painRNG = ScenarioStream.make(seed: seed, "pain")
        var energyRNG = ScenarioStream.make(seed: seed, "energy")
        var loggingRNG = ScenarioStream.make(seed: seed, "logging")
        var noteRNG = ScenarioStream.make(seed: seed, "notes")
        var weatherRNG = ScenarioStream.make(seed: seed, "weather")
        var bowelRNG = ScenarioStream.make(seed: seed, "bowel")
        var symptomRNGs = scenario.symptoms.map { ScenarioStream.make(seed: seed, "symptom:\($0.name)") }
        var foodRNGs = scenario.foods.map { ScenarioStream.make(seed: seed, "food:\($0.name)") }
        var activityRNGs = scenario.activities.map { ScenarioStream.make(seed: seed, "activity:\($0.name)") }
        var medicationRNGs = scenario.medications.map { ScenarioStream.make(seed: seed, "medication:\($0.name)") }

        let medicationStartNotes: [Int: String] = scenario.medications.reduce(into: [:]) { notes, medication in
            guard medication.startDay >= 0, medication.startDay < count, notes[medication.startDay] == nil else { return }
            notes[medication.startDay] = "Started \(medication.name)"
        }

        var days: [SimulatedDay] = []
        days.reserveCapacity(count)

        var noiseState = 0.0
        var weatherState: String?
        var currentFlare: (start: Int, length: Int)?
        var lastFlareEnd = Int.min / 2

        for i in 0..<count {
            let date = dates[i]
            let weekday = calendar.component(.weekday, from: date)
            let month = calendar.component(.month, from: date)
            let isWeekend = weekday == 1 || weekday == 7
            let isFridayOrSaturday = weekday == 6 || weekday == 7

            // MARK: Flares
            // Fixed draws per day: flare roll and length roll are consumed whether or not used.
            let flareRoll = flareRNG.unit()
            let flareLengthRoll = flareRNG.int(-1...1)
            var flareShift = 0.0
            for driver in flareDrivers {
                let driverDay = i - max(1, driver.lag)
                guard driverDay >= 0 else { continue }
                let value = instantValue(driver.ref, days[driverDay])
                flareShift += driver.effect * 0.15 * ScenarioMath.clamp(value, -2, 2)
            }

            var isFlare = false
            if let flare = currentFlare, i < flare.start + flare.length {
                isFlare = true
            } else {
                currentFlare = nil
                let outsideGap = (i - lastFlareEnd) > 4
                let probability = ScenarioMath.clamp(scenario.flaresPerMonth / 30 + flareShift, 0, 0.9)
                if outsideGap, flareRoll < probability {
                    let length = max(1, min(14, scenario.flareLengthDays + flareLengthRoll))
                    currentFlare = (i, length)
                    lastFlareEnd = i + length - 1
                    isFlare = true
                }
            }

            var flareBump = 0.0
            if isFlare, let flare = currentFlare {
                let position = Double(i - flare.start)
                let shape = sin(Double.pi * (position + 0.5) / Double(flare.length))
                flareBump = scenario.flareIntensity * 0.5 * shape
            }

            // MARK: Severity
            let progress = count > 1 ? Double(i) / Double(count - 1) : 0
            let trend = trendMultiplier(scenario.trend, progress: progress)
            noiseState = 0.7 * noiseState + scenario.noise * 0.15 * noiseRNG.gaussian()
            let weekendRelief = isWeekend ? scenario.weeklyRhythm * 0.08 : 0
            let severity = ScenarioMath.clamp(
                scenario.baselineSeverity * trend + noiseState + flareBump - weekendRelief + cycles.bump[i],
                0, 1
            )

            // MARK: Sleep, hydration, outcomes (pass 1)
            let sleepNoise = sleepRNG.gaussian()
            let bedtimeOffset = sleepRNG.int(-60...60)
            let bedtimeMinute = 22 * 60 + 45 + bedtimeOffset
            let sleepHours = ScenarioMath.clamp(7.3 - 1.6 * severity + 0.7 * sleepNoise, 4, 10)

            let hydrationNoise = hydrationRNG.gaussian()
            let hydration = ScenarioMath.clamp(70 - 15 * severity + 8 * hydrationNoise, 24, 160)

            let painNoise = painRNG.gaussian() * 0.6
            let moodNoise = moodRNG.gaussian() * 0.6
            let energyNoise = energyRNG.gaussian() * 0.6
            let pain = 10 * (0.12 + 0.78 * severity) + painNoise
            let mood = 10 - 10 * (0.1 + 0.7 * severity) + moodNoise
            let energy = 10 - 10 * (0.1 + 0.7 * severity) + 0.9 * (sleepHours - 7.3) + energyNoise

            // MARK: Symptoms
            var symptoms: [SimulatedSymptom] = []
            symptoms.reserveCapacity(scenario.symptoms.count)
            for (k, spec) in scenario.symptoms.enumerated() {
                let noise = symptomRNGs[k].gaussian() * 0.8
                let presenceRoll = symptomRNGs[k].unit()
                let base = 10 * (0.5 * spec.baseline + 0.5 * severity) + spec.flareSensitivity * flareBump * 10
                symptoms.append(SimulatedSymptom(
                    specIndex: k,
                    name: spec.name,
                    isBinary: spec.isBinary,
                    value: ScenarioMath.clamp(base + noise, 0, 10),
                    presenceRoll: presenceRoll,
                    presenceProbability: ScenarioMath.clamp(base / 10, 0, 1)
                ))
            }

            // MARK: Foods
            var foods: [SimulatedFood] = []
            for (j, spec) in scenario.foods.enumerated() {
                let eatRoll = foodRNGs[j].unit()
                let minuteRoll = foodRNGs[j].unit()
                var probability = spec.frequency * (0.85 + 0.3 * severity)
                if isFridayOrSaturday, isWeekendIndulgence(spec.name) {
                    probability *= 1.8
                }
                guard eatRoll < ScenarioMath.clamp(probability, 0, 1) else { continue }
                let window = mealWindow(spec.category, name: spec.name)
                foods.append(SimulatedFood(
                    specIndex: j,
                    name: spec.name,
                    category: spec.category,
                    minuteOfDay: window.lowerBound + Int(minuteRoll * Double(window.upperBound - window.lowerBound + 1))
                ))
            }

            // MARK: Activities
            var activities: [SimulatedActivity] = []
            for (j, spec) in scenario.activities.enumerated() {
                let doRoll = activityRNGs[j].unit()
                let durationRoll = activityRNGs[j].unit()
                let minuteRoll = activityRNGs[j].unit()
                var suppression = 1 - 0.6 * severity
                if spec.intensity == .high {
                    suppression -= 0.3 * severity
                }
                let probability = spec.frequency * ScenarioMath.clamp(suppression, 0.05, 1)
                guard doRoll < ScenarioMath.clamp(probability, 0, 1) else { continue }
                let base = baseActivityMinutes(spec)
                let duration = max(5, Int((Double(base) * (0.8 + 0.4 * durationRoll) / 5).rounded()) * 5)
                let window = spec.category == .rest ? 780...900 : 420...1200
                activities.append(SimulatedActivity(
                    specIndex: j,
                    name: spec.name,
                    category: spec.category,
                    intensity: spec.intensity,
                    durationMinutes: duration,
                    minuteOfDay: window.lowerBound + Int(minuteRoll * Double(window.upperBound - window.lowerBound + 1))
                ))
            }

            // MARK: Medications
            var scheduled: [SimulatedDose] = []
            var asNeeded: [SimulatedDose] = []
            for (j, spec) in scenario.medications.enumerated() {
                let roll = medicationRNGs[j].unit()
                let isActive = i >= spec.startDay && i < (spec.stopDay ?? Int.max)
                if spec.isAsNeeded {
                    // Pain ≥ 6 is the trigger, using the pass-1 pain value.
                    let taken = isActive && pain >= 6 && roll < spec.adherence
                    if taken {
                        asNeeded.append(SimulatedDose(specIndex: j, name: spec.name, dosage: spec.dosage, isAsNeeded: true, wasTaken: true))
                    }
                } else if isActive {
                    scheduled.append(SimulatedDose(
                        specIndex: j,
                        name: spec.name,
                        dosage: spec.dosage,
                        isAsNeeded: false,
                        wasTaken: roll < spec.adherence
                    ))
                }
            }

            // MARK: Bowel movements (draws are fixed: count roll, then three type/time pairs)
            let countRoll = bowelRNG.unit()
            let movementCount = countRoll < 0.15 ? 0 : (countRoll < 0.70 ? 1 : (countRoll < 0.95 ? 2 : 3))
            let bristolCenter = 3.6 + 2.4 * severity
            var bowel: [SimulatedBowelMovement] = []
            for slot in 0..<3 {
                let typeNoise = bowelRNG.gaussian()
                let minuteRoll = bowelRNG.unit()
                guard slot < movementCount else { continue }
                let type = Int(ScenarioMath.clamp(bristolCenter + 0.9 * typeNoise, 1, 7).rounded())
                let minute: Int
                switch slot {
                case 0: minute = 420 + Int(minuteRoll * 180)
                case 1: minute = 840 + Int(minuteRoll * 420)
                default: minute = 960 + Int(minuteRoll * 360)
                }
                bowel.append(SimulatedBowelMovement(bristolType: type, minuteOfDay: minute))
            }

            // MARK: Weather (persistent, seasonal)
            let persistRoll = weatherRNG.unit()
            let pickRoll = weatherRNG.unit()
            if weatherState == nil || persistRoll >= 0.72 {
                weatherState = pickWeather(roll: pickRoll, month: month)
            }

            // MARK: Logging and notes
            let loggingRoll = loggingRNG.unit()
            let logged = !gaps[i] && loggingRoll < scenario.loggingRate

            let noteRoll = noteRNG.unit()
            let poolRoll = noteRNG.unit()
            let noteChance = isFlare ? 0.6 : 0.12
            var note: String? = noteRoll < noteChance ? pickNote(severity: severity, roll: poolRoll) : nil
            if let medicationNote = medicationStartNotes[i] {
                note = medicationNote
            }

            days.append(SimulatedDay(
                index: i,
                date: date,
                dayKey: dayKeys[i],
                weekday: weekday,
                logged: logged,
                inGap: gaps[i],
                isFlare: isFlare,
                severity: severity,
                mood: mood,
                pain: pain,
                energy: energy,
                symptoms: symptoms,
                sleepHours: sleepHours,
                bedtimeMinuteOfDay: bedtimeMinute,
                hydrationOunces: hydration,
                foods: foods,
                activities: activities,
                scheduledMedications: scheduled,
                asNeededMedications: asNeeded,
                bowelMovements: bowel,
                cycleFlow: cycles.flows[i],
                isCycleStart: cycles.starts[i],
                weather: weatherState ?? "Cloudy",
                note: note
            ))
        }

        let applied = applyRelationships(applicable.map(\.relationship), days: &days, scenario: scenario)
        finalize(&days)
        return Output(days: days, appliedRelationships: applied)
    }

    // MARK: Pass 2: planted relationships

    /// Drivers read pass-1 values only. Every driver series is computed before any target moves,
    /// so relationships never chain into each other.
    private static func applyRelationships(
        _ relationships: [DevRelationship],
        days: inout [SimulatedDay],
        scenario: DevScenario
    ) -> [DevRelationship] {
        var pending: [(effect: Double, lag: Int, onset: Int, target: SignalRef, series: [Double], firstPresent: Int)] = []
        var applied: [DevRelationship] = []

        for relationship in relationships {
            guard let driver = resolve(relationship.driver, in: scenario),
                  relationship.target.canBeTarget,
                  let target = resolve(relationship.target, in: scenario) else { continue }
            applied.append(relationship)
            guard target != .flare else { continue }  // Applied inside the day loop.

            let series = centeredSeries(driver, days: days)
            let firstPresent = series.firstIndex { $0 != 0 } ?? 0
            pending.append((relationship.effect, clampLag(relationship.lagDays), max(0, relationship.onsetDays), target, series, firstPresent))
        }

        for item in pending {
            for i in 0..<days.count {
                let driverDay = i - item.lag
                guard driverDay >= 0 else { continue }
                let value = item.series[driverDay]
                guard value != 0 else { continue }

                let ramp = item.onset > 0
                    ? min(1, Double(max(0, driverDay - item.firstPresent)) / Double(item.onset))
                    : 1
                let points = item.effect * 3 * value * ramp

                switch item.target {
                case .mood: days[i].mood += points
                case .pain: days[i].pain += points
                case .energy: days[i].energy += points
                case .sleep: days[i].sleepHours += points * 0.3
                case .hydration: days[i].hydrationOunces += points * 10
                case let .symptom(index, isBinary):
                    if isBinary {
                        days[i].symptoms[index].presenceProbability += points / 10
                    } else {
                        days[i].symptoms[index].value += points
                    }
                default: break
                }
            }
        }
        return applied
    }

    /// Per-day driver values for pass 2. Continuous signals are centred on their series mean.
    private static func centeredSeries(_ ref: SignalRef, days: [SimulatedDay]) -> [Double] {
        switch ref {
        case .mood:
            let mean = average(days.map(\.mood))
            return days.map { ($0.mood - mean) / 3 }
        case .pain:
            let mean = average(days.map(\.pain))
            return days.map { ($0.pain - mean) / 3 }
        case .energy:
            let mean = average(days.map(\.energy))
            return days.map { ($0.energy - mean) / 3 }
        case .sleep:
            return days.map { ($0.sleepHours - 7) / 2 }
        case .hydration:
            let mean = average(days.map(\.hydrationOunces))
            return days.map { ($0.hydrationOunces - mean) / 25 }
        case .flare:
            return days.map { $0.isFlare ? 1 : 0 }
        case let .symptom(index, isBinary):
            if isBinary {
                return days.map { $0.symptoms[index].isPresent ? 1 : 0 }
            }
            let mean = average(days.map { $0.symptoms[index].value })
            return days.map { ($0.symptoms[index].value - mean) / 3 }
        case let .medication(index):
            return days.map { $0.tookMedication(specIndex: index) ? 1 : 0 }
        case let .food(index):
            return days.map { day in day.foods.contains { $0.specIndex == index } ? 1 : 0 }
        case let .activity(index):
            return days.map { day in day.activities.contains { $0.specIndex == index } ? 1 : 0 }
        }
    }

    /// Fixed-scale version used inside the day loop, where a series mean is not yet known.
    private static func instantValue(_ ref: SignalRef, _ day: SimulatedDay) -> Double {
        switch ref {
        case .mood: (day.mood - 5) / 3
        case .pain: (day.pain - 5) / 3
        case .energy: (day.energy - 5) / 3
        case .sleep: (day.sleepHours - 7) / 2
        case .hydration: (day.hydrationOunces - 70) / 25
        case .flare: day.isFlare ? 1 : 0
        case let .symptom(index, isBinary):
            isBinary ? (day.symptoms[index].isPresent ? 1 : 0) : (day.symptoms[index].value - 5) / 3
        case let .medication(index): day.tookMedication(specIndex: index) ? 1 : 0
        case let .food(index): day.foods.contains { $0.specIndex == index } ? 1 : 0
        case let .activity(index): day.activities.contains { $0.specIndex == index } ? 1 : 0
        }
    }

    // MARK: Helpers

    /// Clamps every value to the range production stores.
    private static func finalize(_ days: inout [SimulatedDay]) {
        for i in days.indices {
            days[i].mood = ScenarioMath.clamp(days[i].mood, 0, 10)
            days[i].pain = ScenarioMath.clamp(days[i].pain, 0, 10)
            days[i].energy = ScenarioMath.clamp(days[i].energy, 0, 10)
            days[i].sleepHours = ScenarioMath.clamp(days[i].sleepHours, 4, 10)
            days[i].hydrationOunces = ScenarioMath.clamp(days[i].hydrationOunces, 0, 512)
            for k in days[i].symptoms.indices {
                days[i].symptoms[k].value = ScenarioMath.clamp(days[i].symptoms[k].value, 0, 10)
            }
        }
    }

    /// Maps a relationship signal to a spec index. Nil when a named spec is not in the scenario,
    /// which makes the relationship silently skip.
    static func resolve(_ signal: DevSignal, in scenario: DevScenario) -> SignalRef? {
        switch signal {
        case .mood:
            return .mood
        case .pain:
            return .pain
        case .energy:
            return .energy
        case .sleepHours:
            return .sleep
        case .hydration:
            return .hydration
        case .flare:
            return .flare
        case .symptom(let name):
            guard let index = index(of: name, in: scenario.symptoms.map(\.name)) else { return nil }
            return .symptom(index: index, isBinary: scenario.symptoms[index].isBinary)
        case .medication(let name):
            guard let index = index(of: name, in: scenario.medications.map(\.name)) else { return nil }
            return .medication(index: index)
        case .food(let name):
            guard let index = index(of: name, in: scenario.foods.map(\.name)) else { return nil }
            return .food(index: index)
        case .activity(let name):
            guard let index = index(of: name, in: scenario.activities.map(\.name)) else { return nil }
            return .activity(index: index)
        }
    }

    private static func index(of name: String, in names: [String]) -> Int? {
        names.firstIndex { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    private static func clampLag(_ lag: Int) -> Int {
        min(7, max(0, lag))
    }

    private static func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    /// 1.15 → 0.7 (improving), 0.85 → 1.3 (worsening), 1.1 → 0.75 → 1.15 (relapsing), else 1.
    static func trendMultiplier(_ trend: DevTrend, progress: Double) -> Double {
        switch trend {
        case .stable:
            return 1
        case .improving:
            return 1.15 + (0.7 - 1.15) * progress
        case .worsening:
            return 0.85 + (1.3 - 0.85) * progress
        case .relapsing:
            if progress < 0.6 {
                return 1.1 + (0.75 - 1.1) * (progress / 0.6)
            }
            return 0.75 + (1.15 - 0.75) * ((progress - 0.6) / 0.4)
        }
    }

    /// Non-overlapping gaps of 3–10 days, never on day 0 or in the last three days, and always
    /// separated from one another by at least one logged day.
    private static func planGaps(count: Int, gapCount: Int, rng: inout ScenarioRandom) -> [Bool] {
        var gap = [Bool](repeating: false, count: count)
        guard count >= 8, gapCount > 0 else { return gap }
        var occupied = [Bool](repeating: false, count: count)
        let lastGapDay = count - 4
        for _ in 0..<gapCount {
            for _ in 0..<50 {
                let length = rng.int(3...10)
                let start = rng.int(1...lastGapDay)
                let end = start + length - 1
                guard end <= lastGapDay else { continue }
                let lower = max(0, start - 1)
                let upper = min(count - 1, end + 1)
                if (lower...upper).contains(where: { occupied[$0] }) { continue }
                for d in start...end { gap[d] = true }
                for d in lower...upper { occupied[d] = true }
                break
            }
        }
        return gap
    }

    private struct CyclePlan {
        var flows: [FlowLevel?]
        var starts: [Bool]
        var bump: [Double]
    }

    /// 28 ± 3 day cycles, 4–6 bleeding days, light → heavy → light. Severity rises by 0.06 in the
    /// two days before bleeding and the first two bleeding days.
    private static func planCycles(count: Int, rng: inout ScenarioRandom) -> CyclePlan {
        var plan = CyclePlan(
            flows: [FlowLevel?](repeating: nil, count: count),
            starts: [Bool](repeating: false, count: count),
            bump: [Double](repeating: 0, count: count)
        )
        var cursor = -rng.int(0...27)
        while cursor < count {
            let length = 28 + rng.int(-3...3)
            let bleedingDays = rng.int(4...6)
            for k in 0..<bleedingDays {
                let flowRoll = rng.unit()
                let index = cursor + k
                guard index >= 0, index < count else { continue }
                plan.flows[index] = cycleFlow(position: k, of: bleedingDays, roll: flowRoll)
                if k == 0 { plan.starts[index] = true }
            }
            for offset in -2...1 {
                let index = cursor + offset
                if index >= 0, index < count { plan.bump[index] += 0.06 }
            }
            cursor += length
        }
        return plan
    }

    private static func cycleFlow(position: Int, of total: Int, roll: Double) -> FlowLevel {
        let progress = (Double(position) + 0.5) / Double(total)
        if progress < 0.3 {
            return roll < 0.35 ? .spotting : .light
        }
        if progress < 0.7 {
            return roll < 0.45 ? .heavy : (roll < 0.85 ? .medium : .veryHeavy)
        }
        return roll < 0.5 ? .light : .spotting
    }

    private static func pickWeather(roll: Double, month: Int) -> String {
        let names = ["Sunny", "Cloudy", "Rainy", "Stormy", "Gloomy", "Snow"]
        let weights: [Double]
        switch month {
        case 12, 1, 2: weights = [0.12, 0.25, 0.18, 0.05, 0.20, 0.20]
        case 6, 7, 8: weights = [0.50, 0.20, 0.14, 0.10, 0.06, 0.00]
        default: weights = [0.30, 0.30, 0.18, 0.07, 0.15, 0.00]
        }
        var cumulative = 0.0
        let total = weights.reduce(0, +)
        for (name, weight) in zip(names, weights) {
            cumulative += weight / total
            if roll < cumulative { return name }
        }
        return names[1]
    }

    private static func pickNote(severity: Double, roll: Double) -> String {
        let pool: [String]
        if severity >= 0.65 {
            pool = [
                "Rough night, woke up at 3am",
                "Flare hit hard, mostly stayed in bed",
                "Couldn't concentrate, everything felt heavy",
                "Pain kept me up last night",
                "Had to cancel plans, too unwell",
            ]
        } else if severity >= 0.35 {
            pool = [
                "Some days are harder than others",
                "Meds helped a bit, still tired",
                "Took it easy after lunch",
                "Stiff joints this morning",
                "Headache around the afternoon",
            ]
        } else {
            pool = [
                "Felt pretty good, managed a long walk",
                "Good energy, got things done",
                "Slept well for once",
                "Nice day outside, felt light",
                "Feeling steady today",
            ]
        }
        return pool[min(pool.count - 1, Int(roll * Double(pool.count)))]
    }

    private static func mealWindow(_ category: MealCategory, name: String) -> ClosedRange<Int> {
        switch category {
        case .breakfast: 450...540      // 07:30–09:00
        case .lunch: 720...810          // 12:00–13:30
        case .dinner: 1080...1200       // 18:00–20:00
        case .snack: 840...990          // 14:00–16:30 (afternoon)
        case .beverage:
            isEveningDrink(name) ? 1080...1260 : 480...660   // Morning, except evening drinks
        }
    }

    private static func isEveningDrink(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return lowered.contains("wine") || lowered.contains("beer") || lowered.contains("cocktail")
    }

    /// Foods that the simulated person is more likely to eat on Friday and Saturday.
    private static func isWeekendIndulgence(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return lowered.contains("wine") || lowered.contains("pizza")
    }

    private static func baseActivityMinutes(_ spec: DevActivitySpec) -> Int {
        switch spec.category {
        case .social: 90
        case .chores: 40
        case .wellness: 20
        case .rest: 25
        case .exercise: spec.intensity == .high ? 35 : 30
        case .other: 30
        }
    }
}
#endif
