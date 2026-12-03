#if DEBUG
import SwiftUI

// MARK: - Shared pieces for the Data Lab editors

/// Which editor sheet a list has open. `.new` edits a draft that is only added on "Add";
/// `.edit` writes straight into the scenario so the preview follows every drag.
enum DevEditTarget: Hashable, Identifiable {
    case new
    case edit(UUID)

    var id: DevEditTarget { self }
}

/// Two-way binding to one element of a scenario list, found by id so it stays valid if the
/// list changes while a sheet is closing. `didReplace` sees the old and new value on every
/// write, which is how renames reach relationships.
func devSpecBinding<Spec: Identifiable>(
    _ scenario: Binding<DevScenario>,
    _ list: WritableKeyPath<DevScenario, [Spec]>,
    id: Spec.ID,
    fallback: Spec,
    didReplace: @escaping (_ old: Spec, _ new: Spec, _ updated: inout DevScenario) -> Void = { _, _, _ in }
) -> Binding<Spec> {
    Binding(
        get: { scenario.wrappedValue[keyPath: list].first { $0.id == id } ?? fallback },
        set: { newValue in
            var updated = scenario.wrappedValue
            guard let index = updated[keyPath: list].firstIndex(where: { $0.id == id }) else { return }
            let old = updated[keyPath: list][index]
            updated[keyPath: list][index] = newValue
            didReplace(old, newValue, &updated)
            scenario.wrappedValue = updated
        }
    )
}

extension DevScenario {
    /// Built-in signals, in the order the relationship editor lists them.
    static let builtInSignals: [DevSignal] = [.mood, .pain, .energy, .sleepHours, .hydration, .flare]

    /// Points every relationship that uses `old` at `new`. Called when a spec is renamed.
    mutating func replaceSignal(_ old: DevSignal, with new: DevSignal) {
        guard old != new else { return }
        for index in relationships.indices {
            if relationships[index].driver == old { relationships[index].driver = new }
            if relationships[index].target == old { relationships[index].target = new }
        }
    }

    /// True when a signal names a symptom, medication, food or activity this scenario doesn't have.
    func isMissing(_ signal: DevSignal) -> Bool {
        switch signal {
        case .symptom(let name): !symptoms.contains { $0.name == name }
        case .medication(let name): !medications.contains { $0.name == name }
        case .food(let name): !foods.contains { $0.name == name }
        case .activity(let name): !activities.contains { $0.name == name }
        case .mood, .pain, .energy, .sleepHours, .hydration, .flare: false
        }
    }

    /// True when the signal's tracker is switched off, so a relationship using it won't show up in the data.
    func isTrackingOff(_ signal: DevSignal) -> Bool {
        switch signal {
        case .mood: !tracking.mood
        case .pain: !tracking.pain
        case .energy: !tracking.energy
        case .sleepHours: !tracking.sleep
        case .hydration: !tracking.hydration
        case .flare: !tracking.flareToggle
        case .symptom: !tracking.symptoms
        case .medication: !tracking.medications
        case .food: !tracking.meals
        case .activity: !tracking.activities
        }
    }

    /// "Day 30 · Mar 3" for a day index, using the scenario's current end date.
    func dayLabel(_ day: Int) -> String {
        let start = dateRange().lowerBound
        guard let date = Calendar.current.date(byAdding: .day, value: day, to: start) else {
            return "Day \(day)"
        }
        return "Day \(day) · \(date.formatted(.dateTime.month(.abbreviated).day()))"
    }
}

extension DevWriteMode {
    /// One line under the write-mode picker explaining what the choice does.
    var explanation: String {
        switch self {
        case .replaceAll: "Deletes all tracked data first, then writes this scenario."
        case .mergeKeepExisting: "Keeps what's already logged. Only days without a log are filled."
        }
    }
}

enum DataLabFormat {
    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    /// "+0.6", "−0.65", "0". Uses a true minus sign.
    static func signed(_ value: Double) -> String {
        var text = String(format: "%+.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text.replacingOccurrences(of: "-", with: "−")
    }

    static func days(_ count: Int) -> String {
        count == 1 ? "1 day" : "\(count) days"
    }

    static func flaresPerMonth(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value)) / mo" : String(format: "%.1f / mo", value)
    }
}

// MARK: - Header, rows and badges

/// Small uppercase section title, matching `DevGroup`'s header.
struct DataLabHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.6)
            .foregroundStyle(CloveColors.secondaryText)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Row layout for list items inside a `DevGroup`: a tinted icon, stacked title and
/// subtitle, and a trailing accessory. Same metrics as `DevRowLabel`, but the content can
/// hold badges and warnings.
struct DataLabRow<Content: View, Trailing: View>: View {
    let icon: String
    let tint: Color
    let content: Content
    let trailing: Trailing

    init(
        icon: String,
        tint: Color,
        @ViewBuilder content: () -> Content,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.icon = icon
        self.tint = tint
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 14) {
            DevIcon(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                content
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: DevStyle.rowMinHeight)
        .contentShape(Rectangle())
    }
}

struct DataLabChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(CloveColors.secondaryText.opacity(0.5))
            .accessibilityHidden(true)
    }
}

/// Capsule tag such as "Yes/No" or "+0.6".
struct DataLabBadge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
            .fixedSize()
    }
}

/// Thin proportional bar, used as an at-a-glance value for 0...1 settings.
struct DataLabMiniBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(CloveColors.secondaryText.opacity(0.15))
                Capsule().fill(tint)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(width: 52, height: 6)
        .accessibilityHidden(true)
    }
}

// MARK: - Form controls for sheets

/// Labelled 0...1 (or custom range) slider for use inside a `Form` section.
struct DataLabSlider: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double = 0.05
    var format: (Double) -> String = DataLabFormat.percent
    var caption: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value))
                    .monospacedDigit()
                    .foregroundStyle(Theme.shared.accent)
            }
            Slider(value: $value, in: range, step: step)
                .tint(Theme.shared.accent)
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Shared chrome for the Data Lab editor sheets: a grouped form, Cancel/Add for new items,
/// Done for existing ones, and an optional Delete. Sheets open at medium or large height.
struct SpecSheet<Content: View>: View {
    let title: String
    let isNew: Bool
    let canCommit: Bool
    let onCommit: () -> Void
    let onDelete: (() -> Void)?
    let content: Content

    @Environment(\.dismiss) private var dismiss

    init(
        title: String,
        isNew: Bool,
        canCommit: Bool = true,
        onCommit: @escaping () -> Void = {},
        onDelete: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.isNew = isNew
        self.canCommit = canCommit
        self.onCommit = onCommit
        self.onDelete = onDelete
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            Form {
                content
                if !isNew, let onDelete {
                    Section {
                        Button(role: .destructive) {
                            onDelete()
                            dismiss()
                        } label: {
                            Label("Delete", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(DevStyle.screenBackground.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isNew {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Done") {
                        onCommit()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canCommit)
                }
            }
        }
        .tint(Theme.shared.accent)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// Tappable pill that scales down slightly while pressed. Used for the bottom primary action.
struct DataLabPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}
#endif
