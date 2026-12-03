#if DEBUG
import SwiftUI
import UIKit

/// Data Lab: shape a synthetic history with live preview, then write it to the database.
///
/// The scenario is edited in place and persisted (debounced) so leaving and coming back
/// picks up where you left off. Nothing is written until "Generate" is tapped.
struct DataLabView: View {
    @Environment(DevMenu.self) private var devMenu

    @State private var scenario: DevScenario = DevScenarioStore.loadLast()
    @State private var savedScenarios: [DevSavedScenario] = []
    @State private var highlightedTemplate: String?
    @State private var confirmReplace = false
    @State private var showSaveAlert = false
    @State private var saveName = ""

    var body: some View {
        DevScreen("Data Lab") {
            ScenarioPreviewCard(scenario: scenario)
            startFromSection
            TimelineSection(scenario: $scenario)
            HealthShapeSection(scenario: $scenario)
            TrackingSection(scenario: $scenario)
            // Only show editors for trackers that are on, so it's clear what still needs setting up.
            if scenario.tracking.symptoms {
                SymptomsEditorSection(scenario: $scenario)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if scenario.tracking.medications {
                MedicationsSection(scenario: $scenario)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if scenario.tracking.meals {
                FoodsSection(scenario: $scenario)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if scenario.tracking.activities {
                ActivitiesSection(scenario: $scenario)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            RelationshipsSection(scenario: $scenario)
            SeedSection(scenario: $scenario)
        }
        .animation(.snappy, value: scenario.tracking)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            generateBar
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                moreMenu
            }
        }
        .task(id: scenario) {
            // Debounced: persist once edits settle, not on every slider tick.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            DevScenarioStore.saveLast(scenario)
        }
        .onDisappear {
            DevScenarioStore.saveLast(scenario)
        }
        .onChange(of: scenario.lengthDays) { _, _ in
            // Shrinking the timeline pulls medication days back inside it.
            scenario = DevScenarioStore.normalized(scenario)
        }
        .onAppear(perform: reloadSaved)
        .confirmationDialog(
            "Replace all tracked data?",
            isPresented: $confirmReplace,
            titleVisibility: .visible
        ) {
            Button("Replace and generate", role: .destructive) { generate() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes all tracked data and replaces it.")
        }
        .alert("Save scenario", isPresented: $showSaveAlert) {
            TextField("Name", text: $saveName)
            Button("Save") { saveCurrent() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saved scenarios appear under Load saved in the menu.")
        }
    }

    // MARK: Start from

    private var startFromSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            DataLabHeader("Start from")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(DevPresets.scenarioTemplates) { preset in
                        Button {
                            load(preset)
                        } label: {
                            DevChip(
                                title: preset.title,
                                icon: preset.icon,
                                tint: preset.tint,
                                isSelected: highlightedTemplate == preset.id
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
            }
            .scrollClipDisabled()
            Text("Loads a preset into the editor. Nothing is written until you generate.")
                .font(.caption)
                .foregroundStyle(CloveColors.secondaryText)
                .padding(.horizontal, 4)
        }
        .task(id: highlightedTemplate) {
            guard highlightedTemplate != nil else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            highlightedTemplate = nil
        }
    }

    // MARK: Generate

    private var generateBar: some View {
        VStack(spacing: 0) {
            Button {
                if scenario.writeMode == .replaceAll {
                    confirmReplace = true
                } else {
                    generate()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars")
                        .font(.headline)
                    Text("Generate \(scenario.lengthDays) days")
                        .font(.headline.weight(.bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Theme.shared.accent.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: Theme.shared.accent.opacity(0.3), radius: 12, y: 6)
            }
            .buttonStyle(DataLabPressStyle())
            .accessibilityHint(scenario.writeMode == .replaceAll ? "Asks for confirmation first" : "Fills in days without a log")
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func generate() {
        let snapshot = scenario
        devMenu.run("Generating \(snapshot.lengthDays) days…") {
            try ScenarioEngine.apply(snapshot).bannerText
        }
    }

    // MARK: More menu

    private var moreMenu: some View {
        Menu {
            Button {
                saveName = scenario.name == "Custom" ? "" : scenario.name
                showSaveAlert = true
            } label: {
                Label("Save as…", systemImage: "square.and.arrow.down")
            }

            Menu {
                if savedScenarios.isEmpty {
                    Text("No saved scenarios yet")
                } else {
                    ForEach(savedScenarios) { saved in
                        Menu(saved.name) {
                            Button {
                                load(saved)
                            } label: {
                                Label("Load", systemImage: "arrow.down.doc")
                            }
                            Button(role: .destructive) {
                                delete(saved)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            } label: {
                Label("Load saved", systemImage: "tray.full")
            }

            Divider()

            Button {
                scenario = .default
            } label: {
                Label("Reset to defaults", systemImage: "arrow.counterclockwise")
            }

            Button {
                copyJSON()
            } label: {
                Label("Copy scenario JSON", systemImage: "doc.on.clipboard")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .accessibilityLabel("More")
        }
    }

    // MARK: Actions

    private func load(_ preset: DevPreset) {
        guard let template = preset.scenario else { return }
        scenario = DevScenarioStore.normalized(template)
        highlightedTemplate = preset.id
    }

    private func load(_ saved: DevSavedScenario) {
        scenario = DevScenarioStore.normalized(saved.scenario)
        devMenu.notify("Loaded “\(saved.name)”", style: .info)
    }

    private func delete(_ saved: DevSavedScenario) {
        DevScenarioStore.delete(named: saved.name)
        reloadSaved()
        devMenu.notify("Deleted “\(saved.name)”", style: .info)
    }

    private func saveCurrent() {
        let name = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            devMenu.notify("Give the scenario a name first.", style: .failure)
            return
        }
        scenario.name = name
        DevScenarioStore.save(scenario, as: name)
        reloadSaved()
        devMenu.notify("Saved “\(name)”", style: .info)
    }

    private func copyJSON() {
        guard let json = DevScenarioStore.json(scenario) else {
            devMenu.notify("Couldn't encode the scenario.", style: .failure)
            return
        }
        UIPasteboard.general.string = json
        devMenu.notify("Scenario JSON copied", style: .info)
    }

    private func reloadSaved() {
        savedScenarios = DevScenarioStore.savedScenarios()
    }
}

#Preview {
    NavigationStack {
        DataLabView()
    }
    .environment(DevMenu.shared)
    .environment(AppState())
}
#endif
