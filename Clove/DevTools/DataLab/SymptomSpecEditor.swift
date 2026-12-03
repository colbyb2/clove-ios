#if DEBUG
import SwiftUI

// MARK: - Symptoms list

struct SymptomsEditorSection: View {
    @Binding var scenario: DevScenario
    @State private var editing: DevEditTarget?

    private let tint: Color = .purple

    var body: some View {
        DevGroup("Symptoms", footer: "Yes/No symptoms log as a single tap. Flare sensitivity sets how hard a flare hits each one.") {
            ForEach(scenario.symptoms) { symptom in
                Button {
                    editing = .edit(symptom.id)
                } label: {
                    DataLabRow(icon: "waveform.path.ecg", tint: tint) {
                        HStack(spacing: 6) {
                            Text(symptom.name)
                                .font(.body)
                                .foregroundStyle(CloveColors.primaryText)
                                .lineLimit(1)
                            if symptom.isBinary {
                                DataLabBadge(text: "Yes/No", tint: tint)
                            }
                        }
                    } trailing: {
                        HStack(spacing: 10) {
                            Text(DataLabFormat.percent(symptom.baseline))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(CloveColors.secondaryText)
                            DataLabMiniBar(fraction: symptom.baseline, tint: tint)
                            DataLabChevron()
                        }
                    }
                }
                .buttonStyle(DevRowButtonStyle())
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            DevActionRow(icon: "plus", tint: Theme.shared.accent, title: "Add symptom") {
                editing = .new
            }
        }
        .animation(.snappy, value: scenario.symptoms.map(\.id))
        .sheet(item: $editing) { target in
            switch target {
            case .new:
                NewSymptomSheet(takenNames: scenario.symptoms.map(\.name)) { added in
                    scenario.symptoms.append(added)
                }
            case .edit(let id):
                SymptomSpecSheet(
                    spec: symptomBinding(id),
                    isNew: false,
                    takenNames: [],
                    onDelete: {
                        scenario.symptoms.removeAll { $0.id == id }
                    }
                )
            }
        }
    }

    /// Edits write straight into the scenario. A rename also repoints any relationship that
    /// used the old name, so renaming never silently orphans a planted signal.
    private func symptomBinding(_ id: UUID) -> Binding<DevSymptomSpec> {
        devSpecBinding($scenario, \.symptoms, id: id, fallback: DevSymptomSpec(name: "")) { old, new, updated in
            updated.replaceSignal(.symptom(old.name), with: .symptom(new.name))
        }
    }
}

// MARK: - Sheets

/// Owns the draft for an "Add symptom" sheet. The draft only reaches the scenario on Add.
private struct NewSymptomSheet: View {
    let takenNames: [String]
    let onAdd: (DevSymptomSpec) -> Void

    @State private var draft = DevSymptomSpec(name: "")

    var body: some View {
        SymptomSpecSheet(
            spec: $draft,
            isNew: true,
            takenNames: takenNames,
            onCommit: { onAdd(draft) }
        )
    }
}

struct SymptomSpecSheet: View {
    @Binding var spec: DevSymptomSpec
    let isNew: Bool
    let takenNames: [String]
    var onCommit: () -> Void = {}
    var onDelete: (() -> Void)? = nil

    private static let suggestions = [
        "Fatigue", "Brain Fog", "Headache", "Migraine", "Nausea", "Joint Pain",
        "Back Pain", "Muscle Aches", "Dizziness", "Anxiety", "Insomnia", "Bloating",
    ]

    private var trimmedName: String {
        spec.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var unusedSuggestions: [String] {
        let taken = Set(takenNames.map { $0.lowercased() })
        return Self.suggestions.filter { !taken.contains($0.lowercased()) }
    }

    var body: some View {
        SpecSheet(
            title: isNew ? "New symptom" : "Symptom",
            isNew: isNew,
            canCommit: !trimmedName.isEmpty,
            onCommit: onCommit,
            onDelete: onDelete
        ) {
            Section {
                TextField("Name", text: $spec.name)
                    .textInputAutocapitalization(.words)
                Toggle("Yes / No", isOn: $spec.isBinary)
            } footer: {
                Text(spec.isBinary
                     ? "Logged as present or not on each day."
                     : "Logged on a 0 to 10 scale.")
            }

            Section {
                DataLabSlider(
                    title: "Typical severity",
                    value: $spec.baseline,
                    caption: "How bad it usually is, compared with overall severity."
                )
                DataLabSlider(
                    title: "Flare sensitivity",
                    value: $spec.flareSensitivity,
                    caption: "How hard a flare pushes this symptom."
                )
            } header: {
                Text("Behaviour")
            }

            if isNew, !unusedSuggestions.isEmpty {
                Section {
                    SuggestionChips(names: unusedSuggestions) { picked in
                        spec.name = picked
                    }
                } header: {
                    Text("Suggestions")
                }
            }
        }
    }
}

/// Horizontal row of tappable name chips.
struct SuggestionChips: View {
    let names: [String]
    let onPick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names, id: \.self) { name in
                    Button {
                        onPick(name)
                    } label: {
                        DevChip(title: name, icon: "plus", tint: Theme.shared.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }
}
#endif
