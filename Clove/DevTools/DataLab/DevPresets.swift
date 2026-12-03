#if DEBUG
import SwiftUI

/// A one-tap environment setup shown as a chip on the dev menu home screen.
struct DevPreset: Identifiable {
    enum Kind {
        /// Generate this scenario (respecting its writeMode).
        case scenario(DevScenario)
        /// Wipe everything and return to onboarding, like a brand-new install.
        case freshInstall
    }

    let id: String
    let title: String
    let icon: String
    let tint: Color
    /// One sentence shown in the confirmation dialog.
    let detail: String
    let kind: Kind
}

extension DevPreset {
    /// The scenario this preset generates, or nil for the fresh-install reset.
    var scenario: DevScenario? {
        switch kind {
        case .scenario(let scenario): scenario
        case .freshInstall: nil
        }
    }
}

enum DevPresets {
    static let all: [DevPreset] = [
        DevPreset(
            id: "freshInstall",
            title: "Fresh install",
            icon: "sparkles",
            tint: .mint,
            detail: "Erases every log and setting, then drops you back into onboarding.",
            kind: .freshInstall
        ),
        DevPreset(
            id: "newUser",
            title: "New user",
            icon: "leaf.fill",
            tint: .green,
            detail: "Five days of logs with two symptoms and one medication. Checks the not-enough-data states.",
            kind: .scenario(newUser)
        ),
        DevPreset(
            id: "sixMonthChronic",
            title: "Six-month chronic",
            icon: "calendar",
            tint: .blue,
            detail: "Half a year of steady, realistic history. The general-purpose dataset.",
            kind: .scenario(sixMonthChronic)
        ),
        DevPreset(
            id: "flareHeavy",
            title: "Flare-heavy",
            icon: "flame.fill",
            tint: .red,
            detail: "Three flares a month at high intensity, with flares planted to bring on next-day fatigue.",
            kind: .scenario(flareHeavy)
        ),
        DevPreset(
            id: "medSwitch",
            title: "Med switch",
            icon: "pills.fill",
            tint: .teal,
            detail: "Gabapentin stops on day 90 as Duloxetine starts, with a pain effect that takes four weeks to ramp in.",
            kind: .scenario(medSwitch)
        ),
        DevPreset(
            id: "sparseLogger",
            title: "Sparse logger",
            icon: "calendar.badge.minus",
            tint: .orange,
            detail: "Logs on fewer than half the days, with six gaps. Checks how thin data is handled.",
            kind: .scenario(sparseLogger)
        ),
        DevPreset(
            id: "steadyImprover",
            title: "Steady improver",
            icon: "chart.line.uptrend.xyaxis",
            tint: .indigo,
            detail: "A year of gradual improvement with smooth day-to-day lines.",
            kind: .scenario(steadyImprover)
        ),
        DevPreset(
            id: "lapsedUser",
            title: "Lapsed user",
            icon: "moon.zzz.fill",
            tint: .purple,
            detail: "Ninety days of logs that stopped 45 days ago. Checks empty recent days and welcome-back states.",
            kind: .scenario(lapsedUser)
        ),
        DevPreset(
            id: "cycleTracker",
            title: "Cycle tracker",
            icon: "moon.circle.fill",
            tint: .pink,
            detail: "Six months with cycle and bowel movement tracking switched on.",
            kind: .scenario(cycleTracker)
        ),
        DevPreset(
            id: "kitchenSink",
            title: "Kitchen sink",
            icon: "square.stack.3d.up.fill",
            tint: .brown,
            detail: "Two years with every tracker on, 8 symptoms, 5 meds, 12 foods, 8 activities and 8 relationships. A performance stress test.",
            kind: .scenario(kitchenSink)
        ),
    ]

    /// Presets that load into the Data Lab editor ("Start from"). Excludes the fresh-install reset.
    static var scenarioTemplates: [DevPreset] {
        all.filter { $0.scenario != nil }
    }

    /// Runs the preset through `DevMenu.shared.run` (progress overlay, banner, app reload).
    @MainActor
    static func apply(_ preset: DevPreset) {
        switch preset.kind {
        case .freshInstall:
            DevMenu.shared.run("Resetting to a fresh install…") {
                try DevStateActions.factoryReset()
                return "Fresh install. Onboarding is next."
            }
        case .scenario(let scenario):
            DevMenu.shared.run("Applying \(preset.title)…") {
                try ScenarioEngine.apply(scenario).bannerText
            }
        }
    }

    // MARK: Scenario definitions

    private static let newUser = DevScenario(
        name: "New user",
        seed: 0x5E01,
        lengthDays: 5,
        endsDaysAgo: 0,
        loggingRate: 1.0,
        gapCount: 0,
        symptoms: Array(DevSymptomSpec.defaults.prefix(2)),
        medications: Array(DevMedicationSpec.defaults.prefix(1)),
        relationships: []
    )

    private static let sixMonthChronic = DevScenario(
        name: "Six-month chronic",
        seed: 0x5E02,
        lengthDays: 180
    )

    private static let flareHeavy = DevScenario(
        name: "Flare-heavy",
        seed: 0x5E03,
        lengthDays: 120,
        baselineSeverity: 0.55,
        flaresPerMonth: 3,
        flareIntensity: 0.85,
        relationships: DevRelationship.defaults + [
            DevRelationship(driver: .flare, target: .symptom("Fatigue"), effect: 0.6, lagDays: 1),
        ]
    )

    private static let medSwitch = DevScenario(
        name: "Med switch",
        seed: 0x5E04,
        lengthDays: 180,
        trend: .stable,
        medications: [
            DevMedicationSpec(name: "Gabapentin", dosage: "300 mg", startDay: 0, stopDay: 90, adherence: 0.85),
            DevMedicationSpec(name: "Duloxetine", dosage: "60 mg", startDay: 90, adherence: 0.9),
            DevMedicationSpec(name: "Vitamin D", dosage: "2000 IU", adherence: 0.8),
        ],
        relationships: [
            DevRelationship(driver: .sleepHours, target: .pain, effect: -0.6, lagDays: 1),
            DevRelationship(driver: .hydration, target: .energy, effect: 0.35),
            DevRelationship(driver: .activity("Walking"), target: .mood, effect: 0.4),
            DevRelationship(driver: .medication("Duloxetine"), target: .pain, effect: -0.7, onsetDays: 28),
        ]
    )

    private static let sparseLogger = DevScenario(
        name: "Sparse logger",
        seed: 0x5E05,
        lengthDays: 240,
        loggingRate: 0.45,
        gapCount: 6
    )

    private static let steadyImprover = DevScenario(
        name: "Steady improver",
        seed: 0x5E06,
        lengthDays: 365,
        trend: .improving,
        noise: 0.2
    )

    private static let lapsedUser = DevScenario(
        name: "Lapsed user",
        seed: 0x5E07,
        lengthDays: 90,
        endsDaysAgo: 45
    )

    private static let cycleTracker = DevScenario(
        name: "Cycle tracker",
        seed: 0x5E08,
        lengthDays: 180,
        tracking: trackingWithCycleAndBowels
    )

    private static let kitchenSink = DevScenario(
        name: "Kitchen sink",
        seed: 0x5E09,
        lengthDays: 730,
        tracking: trackingWithCycleAndBowels,
        symptoms: DevSymptomSpec.defaults + [
            DevSymptomSpec(name: "Brain Fog", baseline: 0.35, flareSensitivity: 0.6),
            DevSymptomSpec(name: "Muscle Aches", baseline: 0.3, flareSensitivity: 0.7),
            DevSymptomSpec(name: "Insomnia", isBinary: true, baseline: 0.3, flareSensitivity: 0.5),
            DevSymptomSpec(name: "Dizziness", isBinary: true, baseline: 0.1, flareSensitivity: 0.3),
        ],
        medications: [
            DevMedicationSpec(name: "Low Dose Naltrexone", dosage: "4.5 mg", startDay: 30, adherence: 0.92),
            DevMedicationSpec(name: "Vitamin D", dosage: "2000 IU", adherence: 0.8),
            DevMedicationSpec(name: "Ibuprofen", dosage: "400 mg", isAsNeeded: true, adherence: 0.7),
            DevMedicationSpec(name: "Gabapentin", dosage: "300 mg", startDay: 0, stopDay: 400, adherence: 0.85),
            DevMedicationSpec(name: "Duloxetine", dosage: "60 mg", startDay: 200, adherence: 0.9),
        ],
        foods: DevFoodSpec.defaults + [
            DevFoodSpec(name: "Yogurt", category: .breakfast, frequency: 0.2),
            DevFoodSpec(name: "Tea", category: .beverage, frequency: 0.4),
        ],
        activities: DevActivitySpec.defaults + [
            DevActivitySpec(name: "Swimming", category: .exercise, intensity: .medium, frequency: 0.1),
        ],
        relationships: DevRelationship.defaults + [
            DevRelationship(driver: .medication("Duloxetine"), target: .pain, effect: -0.7, onsetDays: 28),
            DevRelationship(driver: .flare, target: .symptom("Fatigue"), effect: 0.6, lagDays: 1),
            DevRelationship(driver: .food("Coffee"), target: .sleepHours, effect: -0.4),
        ]
    )

    private static let trackingWithCycleAndBowels: DevTrackingOptions = {
        var tracking = DevTrackingOptions()
        tracking.cycle = true
        tracking.bowelMovements = true
        return tracking
    }()
}
#endif
