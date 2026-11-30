import SwiftUI

/// The same editing layout is used from Today and Settings.
struct MedicationEditorForm<Content: View>: View {
    let title: String
    let actionTitle: String
    let canSave: Bool
    let onSave: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form(content: content)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .background(CloveColors.background)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(actionTitle, action: onSave)
                            .fontWeight(.semibold)
                            .disabled(!canSave)
                    }
                }
                .tint(Theme.shared.accent)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

struct MedicationDetailsFields: View {
    @Binding var name: String
    @Binding var dosage: String
    @Binding var instructions: String
    var showsInstructions = true
    var suggestions: [String] = []
    var renameNote: String? = nil
    var onSuggestion: (String) -> Void = { _ in }

    private enum Field { case name, dosage, instructions }
    @FocusState private var focus: Field?

    var body: some View {
        Section {
            TextField("Medication name", text: $name)
                .font(.body.weight(.medium))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focus, equals: .name)
                .submitLabel(.next)
                .onSubmit { focus = .dosage }
                .accessibilityLabel("Medication name")
            if focus == .name && !suggestions.isEmpty {
                ForEach(suggestions.prefix(3), id: \.self) { suggestion in
                    Button {
                        name = suggestion
                        onSuggestion(suggestion)
                        focus = .dosage
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Label(suggestion, systemImage: "arrow.up.left")
                            .font(.subheadline)
                    }
                    .accessibilityLabel("Use suggestion \(suggestion)")
                }
            }
        } header: {
            Text("Medication")
        } footer: {
            if let renameNote { Text(renameNote) }
        }
        .listRowBackground(CloveColors.card)

        Section {
            LabeledContent("Dose") {
                TextField("e.g., 10 mg", text: $dosage)
                    .multilineTextAlignment(.trailing)
                    .focused($focus, equals: .dosage)
                    .submitLabel(showsInstructions ? .next : .done)
                    .onSubmit { focus = showsInstructions ? .instructions : nil }
                    .accessibilityLabel("Dose, optional")
            }
            if showsInstructions {
                TextField("Instructions, e.g., take with food", text: $instructions, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focus, equals: .instructions)
                    .accessibilityLabel("Instructions, optional")
            }
        } header: {
            Text("Optional details")
        }
        .listRowBackground(CloveColors.card)
    }
}

struct MedicationScheduleControl: View {
    /// 0: every day, 1: as needed, 2: once on the selected day.
    @Binding var selection: Int
    var includesOnce = false
    var onceTitle = "Just today"
    var additionalNote: String? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var explanation: String {
        switch selection {
        case 1: "Available on Today whenever you need it."
        case 2: "Logged once for this day as taken."
        default: "Appears in your daily checklist on Today."
        }
    }

    var body: some View {
        Section {
            if dynamicTypeSize.isAccessibilitySize {
                picker.pickerStyle(.menu)
            } else {
                picker.pickerStyle(.segmented)
                    .padding(.vertical, 4)
            }
        } header: {
            Text("Tracking")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(explanation)
                if let additionalNote { Text(additionalNote) }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: selection)
        }
        .listRowBackground(CloveColors.card)
        .onChange(of: selection) { _, _ in
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private var picker: some View {
        Picker("Tracking", selection: $selection) {
            Text("Daily").tag(0)
            Text("As needed").tag(1)
            if includesOnce { Text(onceTitle).tag(2) }
        }
    }
}

struct MedicationPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: configuration.isPressed)
    }
}
