#if DEBUG
import SwiftUI

// MARK: - Medications list

struct MedicationsSection: View {
    @Binding var scenario: DevScenario
    @State private var editing: DevEditTarget?

    private let tint: Color = .teal

    var body: some View {
        DevGroup("Medications", footer: "Scheduled medications are taken on logged days at the adherence rate. As-needed ones show up on bad days.") {
            ForEach(scenario.medications) { medication in
                Button {
                    editing = .edit(medication.id)
                } label: {
                    DataLabRow(icon: "pills.fill", tint: tint) {
                        Text(medication.name)
                            .font(.body)
                            .foregroundStyle(CloveColors.primaryText)
                            .lineLimit(1)
                        Text(Self.subtitle(for: medication))
                            .font(.caption)
                            .foregroundStyle(CloveColors.secondaryText)
                            .lineLimit(2)
                    } trailing: {
                        DataLabChevron()
                    }
                }
                .buttonStyle(DevRowButtonStyle())
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            DevActionRow(icon: "plus", tint: Theme.shared.accent, title: "Add medication") {
                editing = .new
            }
        }
        .animation(.snappy, value: scenario.medications.map(\.id))
        .sheet(item: $editing) { target in
            switch target {
            case .new:
                NewMedicationSheet(scenario: scenario) { added in
                    scenario.medications.append(added)
                }
            case .edit(let id):
                MedicationSpecSheet(
                    spec: medicationBinding(id),
                    scenario: scenario,
                    isNew: false,
                    onDelete: {
                        scenario.medications.removeAll { $0.id == id }
                    }
                )
            }
        }
    }

    /// "4.5 mg · Day 30 → ongoing", "As needed", "400 mg · As needed".
    static func subtitle(for medication: DevMedicationSpec) -> String {
        let timeline: String
        if medication.isAsNeeded {
            timeline = "As needed"
        } else {
            let stop = medication.stopDay.map { "Day \($0)" } ?? "ongoing"
            timeline = "Day \(medication.startDay) → \(stop)"
        }
        let dosage = medication.dosage.trimmingCharacters(in: .whitespacesAndNewlines)
        return dosage.isEmpty ? timeline : "\(dosage) · \(timeline)"
    }

    private func medicationBinding(_ id: UUID) -> Binding<DevMedicationSpec> {
        devSpecBinding($scenario, \.medications, id: id, fallback: DevMedicationSpec(name: "")) { old, new, updated in
            updated.replaceSignal(.medication(old.name), with: .medication(new.name))
        }
    }
}

// MARK: - Sheets

private struct NewMedicationSheet: View {
    let scenario: DevScenario
    let onAdd: (DevMedicationSpec) -> Void

    @State private var draft = DevMedicationSpec(name: "")

    var body: some View {
        MedicationSpecSheet(
            spec: $draft,
            scenario: scenario,
            isNew: true,
            onCommit: { onAdd(draft) }
        )
    }
}

struct MedicationSpecSheet: View {
    @Binding var spec: DevMedicationSpec
    let scenario: DevScenario
    let isNew: Bool
    var onCommit: () -> Void = {}
    var onDelete: (() -> Void)? = nil

    /// Last day index the scenario covers.
    private var lastDay: Int { max(0, scenario.lengthDays - 1) }
    /// A stop day needs room after the start day.
    private var canStop: Bool { spec.startDay < lastDay }

    private var trimmedName: String {
        spec.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        SpecSheet(
            title: isNew ? "New medication" : "Medication",
            isNew: isNew,
            canCommit: !trimmedName.isEmpty,
            onCommit: onCommit,
            onDelete: onDelete
        ) {
            Section {
                TextField("Name", text: $spec.name)
                    .textInputAutocapitalization(.words)
                TextField("Dosage (optional)", text: $spec.dosage)
                Toggle("As needed", isOn: $spec.isAsNeeded)
            } footer: {
                Text(spec.isAsNeeded
                     ? "Taken on bad days, at the adherence rate below."
                     : "Taken on logged days, from the start day onward.")
            }

            Section {
                Stepper(value: startBinding, in: 0...lastDay) {
                    LabeledContent("Starts", value: scenario.dayLabel(spec.startDay))
                }
                Toggle("Stops", isOn: stopsBinding)
                    .disabled(!canStop && spec.stopDay == nil)
                if spec.stopDay != nil, canStop {
                    Stepper(value: stopValueBinding, in: (spec.startDay + 1)...lastDay) {
                        LabeledContent("Stops", value: scenario.dayLabel(spec.stopDay ?? spec.startDay + 1))
                    }
                }
            } header: {
                Text("Schedule")
            } footer: {
                Text(canStop
                     ? "Leave “Stops” off to keep taking it through the end."
                     : "Starts on the last day, so there's no room for a stop date.")
            }

            Section {
                DataLabSlider(
                    title: "Adherence",
                    value: $spec.adherence,
                    caption: "How often a scheduled dose is taken on a logged day."
                )
            }
        }
    }

    // MARK: Bindings that keep the days valid

    private var startBinding: Binding<Int> {
        Binding(
            get: { spec.startDay },
            set: { newStart in
                spec.startDay = newStart
                if let stop = spec.stopDay, stop <= newStart {
                    spec.stopDay = newStart < lastDay ? newStart + 1 : nil
                }
            }
        )
    }

    private var stopsBinding: Binding<Bool> {
        Binding(
            get: { spec.stopDay != nil },
            set: { on in
                spec.stopDay = (on && canStop) ? min(spec.startDay + 30, lastDay) : nil
            }
        )
    }

    private var stopValueBinding: Binding<Int> {
        Binding(
            get: { spec.stopDay ?? (spec.startDay + 1) },
            set: { spec.stopDay = $0 }
        )
    }
}
#endif
