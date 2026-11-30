import SwiftUI

struct SettingsRouteScreen: View {
    let route: SettingsRoute
    @Environment(UserSettingsViewModel.self) private var viewModel

    var body: some View {
        destination
            .navigationBarTitleDisplayMode(.inline)
            .settingsHighlight(route.primaryAnchor, label: SettingsDestinations.label(for: route))
    }

    @ViewBuilder
    private var destination: some View {
        switch route {
        case .medications, .manageMedications:
            MedicationSetupSheet()
        case .medicationHistory:
            MedicationTimelineView()
                .navigationTitle("Medication History")
        case .arrangeToday:
            TodayLayoutSettingsView(settings: viewModel.settings)
        case .tracking:
            TrackingSettingsView()
        case .whatToTrack:
            CustomizeTrackerView()
        case .symptoms:
            TrackedSymptomsSettingsView()
        case .customMetrics:
            ManageCustomMetricsView()
        case .hydration:
            HydrationSettingsView()
        case .cycle:
            CycleOverviewView()
        case .foods:
            ManageFoodsView()
        case .activities:
            ManageActivitiesView()
        case .reminders:
            DailyReminderView()
        case .insights:
            InsightsSettingsPage()
        case .insightsCustomization:
            InsightsCustomizationView()
        case .yourData:
            YourDataSettingsView()
        case .restoreBackup:
            DataImportView(mode: .cloveBackup)
        case .exportData:
            DataExportSheet()
        case .legacyCSVImport:
            DataImportView(mode: .legacyCSV)
        case .appearance:
            AppearanceSettingsView()
        case .theme:
            ThemeCustomizationView()
        case .privacyAndAbout:
            PrivacyAboutSettingsView()
        case .tutorials:
            TutorialSettingsView()
                .environment(TutorialManager.shared)
        case .whatsNew:
            ChangelogView()
        }
    }
}

private struct TrackingSettingsView: View {
    @AppStorage(Constants.HYDRATION_GOAL_OUNCES) private var hydrationGoalOunces = 64
    @AppStorage(Constants.HYDRATION_GOAL_ENABLED) private var hydrationGoalEnabled = true
    @AppStorage(Constants.HYDRATION_UNIT) private var hydrationUnitRawValue = HydrationUnit.fluidOunces.rawValue

    private var hydrationUnit: HydrationUnit {
        HydrationUnit(rawValue: hydrationUnitRawValue) ?? .fluidOunces
    }

    private var hydrationDetail: String {
        hydrationGoalEnabled
            ? "Goal: \(hydrationUnit.formatted(canonicalOunces: hydrationGoalOunces)) per day"
            : "\(hydrationUnit.title), no daily goal"
    }

    var body: some View {
        Form {
            Section("What you log") {
                settingsLink(.whatToTrack, icon: "checklist", color: .blue, title: "What to Track", detail: "Choose the features on Today")
                settingsLink(.symptoms, icon: "bandage.fill", color: .orange, title: "Tracked Symptoms", detail: "Choose symptoms on your daily tracker")
                settingsLink(.customMetrics, icon: "slider.horizontal.3", color: .purple, title: "Custom Metrics", detail: "Create and reorder daily measurements")
                settingsLink(.hydration, icon: "drop.fill", color: .blue, title: "Hydration", detail: hydrationDetail)
                settingsLink(.cycle, icon: "calendar", color: .red, title: "Cycle", detail: "History and predictions")
                settingsLink(.foods, icon: "fork.knife", color: .green, title: "Foods", detail: "Saved foods and favorites")
                settingsLink(.activities, icon: "figure.run", color: .blue, title: "Activities", detail: "Saved activities and favorites")
            }

            Section {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(CloveColors.success)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Automatic Saving")
                            .font(.body)
                        Text("Daily changes save automatically, with status shown on Today")
                            .font(.caption)
                            .foregroundStyle(CloveColors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .settingsHighlight(.automaticSaving, label: "Automatic Saving")
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Automatic Saving")
                .accessibilityHint("Daily changes save automatically, with status shown on Today")
            }
        }
        .navigationTitle("Tracking")
    }

    private func settingsLink(
        _ route: SettingsRoute,
        icon: String,
        color: Color,
        title: String,
        detail: String
    ) -> some View {
        NavigationLink(value: route) {
            SettingsLinkLabel(icon: icon, color: color, title: title, detail: detail)
        }
    }
}

private struct InsightsSettingsPage: View {
    @AppStorage(Constants.LOCAL_ANALYTICS_DIAGNOSTICS) private var localDiagnostics = true

    var body: some View {
        Form {
            Section("Display") {
                NavigationLink(value: SettingsRoute.insightsCustomization) {
                    SettingsLinkLabel(
                        icon: "slider.horizontal.3",
                        color: .purple,
                        title: "Dashboard Complexity",
                        detail: "Choose which insight features appear"
                    )
                }
            }
            Section("On this device") {
                Toggle(isOn: $localDiagnostics) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Local Diagnostics")
                            .font(.body)
                        Text("Stores aggregate reliability and speed counters only on this device")
                            .font(.caption)
                            .foregroundStyle(CloveColors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(minHeight: 44)
                .settingsHighlight(.localDiagnostics, label: "Local Diagnostics")
                .onChange(of: localDiagnostics) { _, enabled in
                    AnalyticsDiagnosticsRecorder.shared.isEnabled = enabled
                }
            }
        }
        .navigationTitle("Insights")
    }
}

private struct YourDataSettingsView: View {
    @State private var backupFlow = CloveBackupFlow()
#if DEBUG
    @State private var showMockDataConfirmation = false
    @State private var mockDataStatus: String?
#endif

    var body: some View {
        Form {
            Section {
                Button {
                    backupFlow.startBackup()
                } label: {
                    YourDataRowLabel(
                        icon: "arrow.up.doc.fill",
                        color: Theme.shared.accent,
                        title: YourDataCopy.backUpYourDataTitle,
                        isBusy: backupFlow.isCreatingBackup
                    )
                }
                .buttonStyle(.plain)
                .disabled(backupFlow.isCreatingBackup)
                .settingsHighlight(.backupData, label: YourDataCopy.backUpYourDataTitle)
                .accessibilityLabel(YourDataCopy.backUpYourDataTitle)
                .accessibilityValue(backupFlow.isCreatingBackup ? "Creating backup" : "")
                .accessibilityHint("Saves a Clove backup of everything you've tracked and your settings")

                NavigationLink(value: SettingsRoute.restoreBackup) {
                    YourDataRowLabel(
                        icon: "arrow.counterclockwise",
                        color: .green,
                        title: YourDataCopy.restoreFromBackupTitle
                    )
                }
                .accessibilityLabel(YourDataCopy.restoreFromBackupTitle)
                .accessibilityHint("Choose a Clove backup file to restore your tracked data and settings")
            } header: {
                Text(YourDataCopy.backupSectionTitle)
            } footer: {
                Text(YourDataCopy.backupSectionFooter)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                NavigationLink(value: SettingsRoute.exportData) {
                    YourDataRowLabel(
                        icon: "tablecells",
                        color: .blue,
                        title: YourDataCopy.exportCSVTitle
                    )
                }
                .accessibilityLabel(YourDataCopy.exportCSVTitle)
                .accessibilityHint("Choose health metrics to export as a CSV spreadsheet")
            } header: {
                Text(YourDataCopy.exportSectionTitle)
            } footer: {
                Text(YourDataCopy.exportSectionFooter)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                NavigationLink(value: SettingsRoute.legacyCSVImport) {
                    Text(YourDataCopy.legacyCSVRestoreTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.vertical, 2)
                }
                .accessibilityLabel(YourDataCopy.legacyCSVRestoreTitle)
                .accessibilityHint("Restore data from a CSV file exported by an older version of Clove")
            } footer: {
                Text(YourDataCopy.legacyCSVRestoreFooter)
                    .fixedSize(horizontal: false, vertical: true)
            }

#if DEBUG
            Section {
                NavigationLink {
                    TipsDebugView()
                } label: {
                    SettingsLinkLabel(icon: "lightbulb", color: .yellow, title: "Tips (Debug)", detail: "Inspect and preview tips")
                }

                Button {
                    showMockDataConfirmation = true
                } label: {
                    SettingsLinkLabel(
                        icon: "wand.and.stars",
                        color: .purple,
                        title: "Load 120 Days of Test Data",
                        detail: "Sample records for trying Insights"
                    )
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .accessibilityHint("Generate sample health records for testing insights")

                if let mockDataStatus {
                    Label(mockDataStatus, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(CloveColors.success)
                }
            } header: {
                Text("Developer Testing")
            } footer: {
                Text("Available only in debug builds. Test data replaces daily logs on overlapping dates.")
            }
#endif
        }
        .navigationTitle(YourDataCopy.screenTitle)
        .cloveBackupPresentation(backupFlow)
#if DEBUG
        .alert("Load Test Data?", isPresented: $showMockDataConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Load 120 Days", role: .destructive) {
                let savedCount = MockDataGenerator.generateAndSaveMockLogs(numberOfDays: 120)
                mockDataStatus = "Loaded \(savedCount) days. Reopen Insights to refresh."
            }
        } message: {
            Text("This adds realistic sample history and replaces daily logs on overlapping dates.")
        }
#endif
    }
}

private struct YourDataRowLabel: View {
    let icon: String
    let color: Color
    let title: String
    var isBusy: Bool = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)

            Text(title)
                .font(.body)
                .foregroundStyle(CloveColors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if isBusy {
                ProgressView()
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

private struct AppearanceSettingsView: View {
    @AppStorage(TipStore.enabledKey) private var tipsEnabled = true

    var body: some View {
        Form {
            Section {
                NavigationLink(value: SettingsRoute.theme) {
                    SettingsLinkLabel(
                        icon: "paintpalette.fill",
                        color: .pink,
                        title: "Theme",
                        detail: "Accent color and contrast"
                    )
                }
                Toggle("Show tips", isOn: $tipsEnabled)
            } footer: {
                Text("Clove follows your device for light and dark. Theme changes the accent color.")
            }
        }
        .navigationTitle("Appearance")
    }
}

private struct PrivacyAboutSettingsView: View {
    private let feedbackURL = URL(string: "https://docs.google.com/forms/d/e/1FAIpQLScdrdNb3RD-OcNnVF0l4L3oa91tfumjloCeYM8Fv4xEXwxzgg/viewform?usp=publish-editor")!

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        return build.map { $0 == version ? version : "\(version) (\($0))" } ?? version
    }

    var body: some View {
        Form {
            Section("Help") {
                NavigationLink(value: SettingsRoute.tutorials) {
                    SettingsLinkLabel(
                        icon: "lightbulb.fill",
                        color: .yellow,
                        title: "Tutorials",
                        detail: "Learn how to use Clove"
                    )
                }
                NavigationLink(value: SettingsRoute.whatsNew) {
                    SettingsLinkLabel(
                        icon: "clock.arrow.circlepath",
                        color: .blue,
                        title: "What's New",
                        detail: "Recent changes and improvements"
                    )
                }
                Link(destination: feedbackURL) {
                    SettingsLinkLabel(
                        icon: "text.bubble.fill",
                        color: Theme.shared.accent,
                        title: "Send Feedback",
                        detail: "Tell us what would make Clove better"
                    )
                }
                .settingsHighlight(.feedback, label: "Send Feedback")
            }

            Section("About") {
                Button(action: showPrivacyPolicy) {
                    SettingsLinkLabel(
                        icon: "hand.raised.fill",
                        color: .blue,
                        title: "Privacy Policy",
                        detail: "How Clove handles your records"
                    )
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .settingsHighlight(.privacyPolicy, label: "Privacy Policy")

                Button(action: showTermsAndConditions) {
                    SettingsLinkLabel(
                        icon: "doc.text.fill",
                        color: .gray,
                        title: "Terms & Conditions",
                        detail: "Terms for using Clove"
                    )
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .settingsHighlight(.terms, label: "Terms & Conditions")

                LabeledContent("Version", value: appVersion)
                    .frame(minHeight: 44)
                    .settingsHighlight(.version, label: "Version")
                    .accessibilityLabel("Version")
                    .accessibilityValue(appVersion)
            }
        }
        .navigationTitle("Privacy & About")
    }

    private func showTermsAndConditions() {
        if let termsPopup = Popups.all.first(where: { $0.id == "termsAndConditions" }) {
            PopupManager.shared.currentPopup = termsPopup
        }
    }

    private func showPrivacyPolicy() {
        PopupManager.shared.currentPopup = ClovePrivacyPolicy.popup
    }
}

private struct TrackedSymptomsSettingsView: View {
    @State private var trackedSymptoms: [TrackedSymptom]

    init() {
        _trackedSymptoms = State(initialValue: SymptomsRepo.shared.getTrackedSymptoms())
    }

    var body: some View {
        EditSymptomsSheet(trackedSymptoms: trackedSymptoms, refresh: loadTrackedSymptoms)
            .navigationTitle("Tracked Symptoms")
    }

    private func loadTrackedSymptoms() {
        trackedSymptoms = SymptomsRepo.shared.getTrackedSymptoms()
    }
}

private struct HydrationSettingsView: View {
    @AppStorage(Constants.HYDRATION_GOAL_OUNCES) private var hydrationGoalOunces = 64
    @AppStorage(Constants.HYDRATION_GOAL_ENABLED) private var goalEnabled = true
    @AppStorage(Constants.HYDRATION_UNIT) private var unitRawValue = HydrationUnit.fluidOunces.rawValue
    @State private var quickAmounts: [Int] = [8, 12, 16]

    private var unit: HydrationUnit { HydrationUnit(rawValue: unitRawValue) ?? .fluidOunces }
    private var goalRange: ClosedRange<Int> {
        unit == .fluidOunces ? 8...256 : 250...7500
    }
    private var goalStep: Int { unit == .fluidOunces ? 8 : 250 }

    var body: some View {
        Form {
            Section {
                Picker("Unit", selection: $unitRawValue) {
                    ForEach(HydrationUnit.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
            } header: {
                Text("Display Unit")
            } footer: {
                Text("Changing units only changes how hydration is displayed. Existing entries keep the same underlying quantity.")
            }

            Section {
                Toggle("Use a daily goal", isOn: $goalEnabled)
                    .frame(minHeight: 44)

                if goalEnabled {
                    VStack(spacing: 8) {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(.blue)
                            .accessibilityHidden(true)
                        Text(unit.formatted(canonicalOunces: hydrationGoalOunces))
                            .font(.system(.title, design: .rounded).bold())
                        Text("per day")
                            .font(.subheadline)
                            .foregroundStyle(CloveColors.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)

                    Stepper("Daily goal", value: displayGoal, in: goalRange, step: goalStep)
                        .frame(minHeight: 44)
                        .accessibilityValue("\(unit.formatted(canonicalOunces: hydrationGoalOunces)) per day")
                }
            } header: {
                Text("Optional Goal")
            } footer: {
                Text("This is a personal tracking target, not medical advice. Hydration needs vary by person and circumstance.")
            }

            Section {
                ForEach(quickAmounts.indices, id: \.self) { index in
                    Stepper(value: quickAmountBinding(at: index), in: quickRange, step: quickStep) {
                        HStack {
                            Text("Button \(index + 1)")
                            Spacer()
                            Text("+\(quickAmounts[index]) \(unit.symbol)")
                                .foregroundStyle(CloveColors.secondaryText)
                        }
                    }
                    .frame(minHeight: 44)
                }
            } header: {
                Text("Quick Add Amounts")
            } footer: {
                Text("These three amounts appear as shortcuts on Today.")
            }
        }
        .navigationTitle("Hydration")
        .onAppear(perform: loadQuickAmounts)
        .onChange(of: unitRawValue) { _, _ in loadQuickAmounts() }
    }

    private var displayGoal: Binding<Int> {
        Binding(
            get: { unit.displayValue(fromCanonicalOunces: hydrationGoalOunces) },
            set: { hydrationGoalOunces = unit.canonicalOunces(fromDisplayValue: $0) }
        )
    }

    private var quickRange: ClosedRange<Int> {
        unit == .fluidOunces ? 1...64 : 50...2000
    }

    private var quickStep: Int { unit == .fluidOunces ? 1 : 50 }

    private func loadQuickAmounts() {
        quickAmounts = HydrationPreferences.quickAmounts(for: unit)
    }

    private func quickAmountBinding(at index: Int) -> Binding<Int> {
        Binding(
            get: { quickAmounts[index] },
            set: { newValue in
                quickAmounts[index] = newValue
                HydrationPreferences.saveQuickAmounts(quickAmounts, for: unit)
            }
        )
    }
}
