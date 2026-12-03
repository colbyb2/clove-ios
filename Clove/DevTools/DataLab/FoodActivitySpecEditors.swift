#if DEBUG
import SwiftUI

// MARK: - Foods

struct FoodsSection: View {
    @Binding var scenario: DevScenario
    @State private var editing: DevEditTarget?

    var body: some View {
        DevGroup("Foods", footer: "Chance each food is eaten on a logged day.") {
            ForEach(scenario.foods) { food in
                Button {
                    editing = .edit(food.id)
                } label: {
                    DataLabRow(icon: food.category.icon, tint: food.category.devTint) {
                        Text(food.name)
                            .font(.body)
                            .foregroundStyle(CloveColors.primaryText)
                            .lineLimit(1)
                    } trailing: {
                        HStack(spacing: 10) {
                            Text(DataLabFormat.percent(food.frequency))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(CloveColors.secondaryText)
                            DataLabChevron()
                        }
                    }
                }
                .buttonStyle(DevRowButtonStyle())
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            DevActionRow(icon: "plus", tint: Theme.shared.accent, title: "Add food") {
                editing = .new
            }
        }
        .animation(.snappy, value: scenario.foods.map(\.id))
        .sheet(item: $editing) { target in
            switch target {
            case .new:
                NewFoodSheet { added in
                    scenario.foods.append(added)
                }
            case .edit(let id):
                FoodSpecSheet(
                    spec: foodBinding(id),
                    isNew: false,
                    onDelete: { scenario.foods.removeAll { $0.id == id } }
                )
            }
        }
    }

    private func foodBinding(_ id: UUID) -> Binding<DevFoodSpec> {
        devSpecBinding($scenario, \.foods, id: id, fallback: DevFoodSpec(name: "", category: .snack, frequency: 0)) { old, new, updated in
            updated.replaceSignal(.food(old.name), with: .food(new.name))
        }
    }
}

private struct NewFoodSheet: View {
    let onAdd: (DevFoodSpec) -> Void

    @State private var draft = DevFoodSpec(name: "", category: .snack, frequency: 0.3)

    var body: some View {
        FoodSpecSheet(spec: $draft, isNew: true, onCommit: { onAdd(draft) })
    }
}

struct FoodSpecSheet: View {
    @Binding var spec: DevFoodSpec
    let isNew: Bool
    var onCommit: () -> Void = {}
    var onDelete: (() -> Void)? = nil

    private var trimmedName: String {
        spec.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        SpecSheet(
            title: isNew ? "New food" : "Food",
            isNew: isNew,
            canCommit: !trimmedName.isEmpty,
            onCommit: onCommit,
            onDelete: onDelete
        ) {
            Section {
                TextField("Name", text: $spec.name)
                    .textInputAutocapitalization(.words)
                Picker("Meal", selection: $spec.category) {
                    ForEach(MealCategory.allCases) { category in
                        Label(category.displayName, systemImage: category.icon).tag(category)
                    }
                }
            }

            Section {
                DataLabSlider(
                    title: "How often",
                    value: $spec.frequency,
                    caption: "Chance it's eaten on a logged day."
                )
            }
        }
    }
}

// MARK: - Activities

struct ActivitiesSection: View {
    @Binding var scenario: DevScenario
    @State private var editing: DevEditTarget?

    var body: some View {
        DevGroup("Activities", footer: "Chance each activity happens on a logged day. The engine scales it down on bad days.") {
            ForEach(scenario.activities) { activity in
                Button {
                    editing = .edit(activity.id)
                } label: {
                    DataLabRow(icon: activity.category.icon, tint: activity.category.devTint) {
                        Text(activity.name)
                            .font(.body)
                            .foregroundStyle(CloveColors.primaryText)
                            .lineLimit(1)
                    } trailing: {
                        HStack(spacing: 10) {
                            Text(DataLabFormat.percent(activity.frequency))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(CloveColors.secondaryText)
                            DataLabChevron()
                        }
                    }
                }
                .buttonStyle(DevRowButtonStyle())
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            DevActionRow(icon: "plus", tint: Theme.shared.accent, title: "Add activity") {
                editing = .new
            }
        }
        .animation(.snappy, value: scenario.activities.map(\.id))
        .sheet(item: $editing) { target in
            switch target {
            case .new:
                NewActivitySheet { added in
                    scenario.activities.append(added)
                }
            case .edit(let id):
                ActivitySpecSheet(
                    spec: activityBinding(id),
                    isNew: false,
                    onDelete: { scenario.activities.removeAll { $0.id == id } }
                )
            }
        }
    }

    private func activityBinding(_ id: UUID) -> Binding<DevActivitySpec> {
        devSpecBinding($scenario, \.activities, id: id, fallback: DevActivitySpec(name: "", category: .other, intensity: .low, frequency: 0)) { old, new, updated in
            updated.replaceSignal(.activity(old.name), with: .activity(new.name))
        }
    }
}

private struct NewActivitySheet: View {
    let onAdd: (DevActivitySpec) -> Void

    @State private var draft = DevActivitySpec(name: "", category: .exercise, intensity: .low, frequency: 0.2)

    var body: some View {
        ActivitySpecSheet(spec: $draft, isNew: true, onCommit: { onAdd(draft) })
    }
}

struct ActivitySpecSheet: View {
    @Binding var spec: DevActivitySpec
    let isNew: Bool
    var onCommit: () -> Void = {}
    var onDelete: (() -> Void)? = nil

    private var trimmedName: String {
        spec.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        SpecSheet(
            title: isNew ? "New activity" : "Activity",
            isNew: isNew,
            canCommit: !trimmedName.isEmpty,
            onCommit: onCommit,
            onDelete: onDelete
        ) {
            Section {
                TextField("Name", text: $spec.name)
                    .textInputAutocapitalization(.words)
                Picker("Category", selection: $spec.category) {
                    ForEach(ActivityCategory.allCases) { category in
                        Label(category.displayName, systemImage: category.icon).tag(category)
                    }
                }
            }

            Section {
                Picker("Intensity", selection: $spec.intensity) {
                    ForEach(ActivityIntensity.allCases) { intensity in
                        Text(intensity.displayName).tag(intensity)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Intensity")
            }

            Section {
                DataLabSlider(
                    title: "How often",
                    value: $spec.frequency,
                    caption: "Chance it happens on a logged day."
                )
            }
        }
    }
}

// MARK: - Category styling

fileprivate extension MealCategory {
    var devTint: Color {
        switch self {
        case .breakfast: .orange
        case .lunch: .teal
        case .dinner: .indigo
        case .snack: .pink
        case .beverage: .brown
        }
    }
}

fileprivate extension ActivityCategory {
    var devTint: Color {
        switch self {
        case .exercise: .green
        case .wellness: .mint
        case .social: .pink
        case .chores: .gray
        case .rest: .indigo
        case .other: .cyan
        }
    }
}
#endif
