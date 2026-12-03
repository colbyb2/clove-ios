#if DEBUG
import SwiftUI

// MARK: - Planted relationships list

struct RelationshipsSection: View {
    @Binding var scenario: DevScenario
    @State private var editing: DevEditTarget?

    private let tint: Color = .indigo

    var body: some View {
        DevGroup(
            "Planted relationships",
            footer: "These are baked into the data so Correlations and Findings have real signals to detect."
        ) {
            ForEach(scenario.relationships) { relationship in
                Button {
                    editing = .edit(relationship.id)
                } label: {
                    DataLabRow(icon: "arrow.triangle.branch", tint: tint) {
                        Text(relationship.summary)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(CloveColors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        statusLine(for: relationship)
                    } trailing: {
                        HStack(spacing: 10) {
                            DataLabBadge(text: DataLabFormat.signed(relationship.effect), tint: badgeTint(relationship.effect))
                            DataLabChevron()
                        }
                    }
                }
                .buttonStyle(DevRowButtonStyle())
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            DevActionRow(icon: "plus", tint: Theme.shared.accent, title: "Plant a relationship") {
                editing = .new
            }
        }
        .animation(.snappy, value: scenario.relationships.map(\.id))
        .sheet(item: $editing) { target in
            switch target {
            case .new:
                NewRelationshipSheet(scenario: scenario) { added in
                    scenario.relationships.append(added)
                }
            case .edit(let id):
                RelationshipSpecSheet(
                    relationship: relationshipBinding(id),
                    scenario: scenario,
                    isNew: false,
                    onDelete: { scenario.relationships.removeAll { $0.id == id } }
                )
            }
        }
    }

    @ViewBuilder
    private func statusLine(for relationship: DevRelationship) -> some View {
        let missing = [relationship.driver, relationship.target].filter { scenario.isMissing($0) }
        if !missing.isEmpty {
            let names = missing.map(\.label).joined(separator: ", ")
            Label("Refers to \(names), which isn't in this scenario", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(CloveColors.error)
                .fixedSize(horizontal: false, vertical: true)
        } else if let off = [relationship.driver, relationship.target].first(where: { scenario.isTrackingOff($0) }) {
            Label("\(off.label) tracking is off, so this won't show up in the data", systemImage: "eye.slash")
                .font(.caption)
                .foregroundStyle(CloveColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } else if relationship.onsetDays > 0 {
            Text("Ramps in over \(DataLabFormat.days(relationship.onsetDays))")
                .font(.caption)
                .foregroundStyle(CloveColors.secondaryText)
        }
    }

    private func badgeTint(_ effect: Double) -> Color {
        effect >= 0 ? CloveColors.orange : CloveColors.blue
    }

    private func relationshipBinding(_ id: UUID) -> Binding<DevRelationship> {
        devSpecBinding($scenario, \.relationships, id: id, fallback: DevRelationship(driver: .mood, target: .pain, effect: 0))
    }
}

// MARK: - Sheets

private struct NewRelationshipSheet: View {
    let scenario: DevScenario
    let onAdd: (DevRelationship) -> Void

    @State private var draft = DevRelationship(driver: .sleepHours, target: .pain, effect: -0.5, lagDays: 1)

    var body: some View {
        RelationshipSpecSheet(
            relationship: $draft,
            scenario: scenario,
            isNew: true,
            onCommit: { onAdd(draft) }
        )
    }
}

struct RelationshipSpecSheet: View {
    @Binding var relationship: DevRelationship
    let scenario: DevScenario
    let isNew: Bool
    var onCommit: () -> Void = {}
    var onDelete: (() -> Void)? = nil

    private var tint: Color {
        relationship.effect >= 0 ? CloveColors.orange : CloveColors.blue
    }

    var body: some View {
        SpecSheet(
            title: isNew ? "New relationship" : "Relationship",
            isNew: isNew,
            onCommit: onCommit,
            onDelete: onDelete
        ) {
            Section {
                Text(relationship.summary)
                    .font(.headline)
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 2)
            } header: {
                Text("Reads as")
            } footer: {
                Text("Once generated, Correlations and Findings should pick this up.")
            }

            Section {
                Picker("Driver", selection: $relationship.driver) {
                    signalOptions(driverGroups)
                }
                Picker("Target", selection: $relationship.target) {
                    signalOptions(targetGroups)
                }
            } header: {
                Text("Cause and effect")
            } footer: {
                Text("Medications, foods and activities can drive a relationship, but they can't be the target.")
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Effect")
                        Spacer()
                        Text(DataLabFormat.signed(relationship.effect))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(tint)
                    }
                    Slider(value: $relationship.effect, in: -1...1, step: 0.05)
                        .tint(tint)
                    HStack {
                        Text("Lowers")
                        Spacer()
                        Text("Raises")
                    }
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
                }
                .padding(.vertical, 2)
            } footer: {
                Text("Strength of the push on the target. Around ±0.5 is clear enough for analysis over 90 days.")
            }

            Section {
                Stepper(value: $relationship.lagDays, in: 0...7) {
                    LabeledContent("Lag", value: lagLabel)
                }
                Stepper(value: $relationship.onsetDays, in: 0...60) {
                    LabeledContent("Ramp-up", value: onsetLabel)
                }
            } header: {
                Text("Timing")
            } footer: {
                Text("Ramp-up delays the full effect, like a medication that takes weeks to work.")
            }
        }
    }

    // MARK: Options

    private struct SignalGroup: Identifiable {
        let title: String
        let signals: [DevSignal]
        var id: String { title }
    }

    private var driverGroups: [SignalGroup] {
        groups(current: relationship.driver, includeChoices: true)
    }

    private var targetGroups: [SignalGroup] {
        groups(current: relationship.target, includeChoices: false)
    }

    /// Built-in signals, then the scenario's symptoms and (for drivers only) its choices.
    /// A signal the scenario no longer has is kept under "Missing" so the picker stays valid.
    private func groups(current: DevSignal, includeChoices: Bool) -> [SignalGroup] {
        var groups: [SignalGroup] = [SignalGroup(title: "Built in", signals: DevScenario.builtInSignals)]
        groups.append(SignalGroup(title: "Symptoms", signals: scenario.symptoms.map { DevSignal.symptom($0.name) }))
        if includeChoices {
            groups.append(SignalGroup(title: "Medications", signals: scenario.medications.map { DevSignal.medication($0.name) }))
            groups.append(SignalGroup(title: "Foods", signals: scenario.foods.map { DevSignal.food($0.name) }))
            groups.append(SignalGroup(title: "Activities", signals: scenario.activities.map { DevSignal.activity($0.name) }))
        }
        if scenario.isMissing(current) {
            groups.append(SignalGroup(title: "Missing from scenario", signals: [current]))
        }
        return groups.filter { !$0.signals.isEmpty }
    }

    @ViewBuilder
    private func signalOptions(_ groups: [SignalGroup]) -> some View {
        ForEach(groups) { group in
            Section(group.title) {
                ForEach(group.signals, id: \.self) { signal in
                    Text(signal.label).tag(signal)
                }
            }
        }
    }

    private var lagLabel: String {
        switch relationship.lagDays {
        case 0: "Same day"
        case 1: "Next day"
        default: "\(relationship.lagDays) days later"
        }
    }

    private var onsetLabel: String {
        relationship.onsetDays == 0 ? "Immediate" : "Over \(DataLabFormat.days(relationship.onsetDays))"
    }
}
#endif
