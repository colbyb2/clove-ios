import SwiftUI
import UIKit

private enum TodaySurface: String {
    case checkIn
    case plans
}

struct TodayView: View {
    @State var viewModel = TodayViewModel()
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @AppStorage(Constants.FOCUSED_CHECK_IN) private var focusedCheckIn = false
    @AppStorage(Constants.PACING_PLANS_ENABLED) private var pacingPlansEnabled = false
    @AppStorage(TipStore.enabledKey) private var tipsEnabled = true
#if DEBUG
    @AppStorage(TipDebugOverrides.forcedKey) private var debugForcedTipID = ""
    @AppStorage(TipDebugOverrides.ignoreKey) private var debugIgnoreTipGates = false
#endif
    @State private var tipRevision = 0
    private let tipStore = TipStore()
    @State private var layoutPreferences = TodayLayoutPreferences.load()
    @State private var selectedSurface: TodaySurface = .checkIn
    @State private var unfinishedPlanCount = 0
    @State private var expandedRatingModule: TodayModule?
    @State private var expandedSymptomID: Int64?

    @State private var showEditSymptoms: Bool = false
    @State private var showQuickAddSymptomSheet: Bool = false
    @State private var showWeatherSelection: Bool = false
    @State private var showNotesEntry: Bool = false
    @State private var showCycleEntry: Bool = false
    @State private var cycleEntryPreset: CycleEntryPreset?
    /// Set when a tip asks Today to scroll to and flash the flare toggle. Never changes the flare value.
    @State private var flareFocusRequest: UUID?
    @State private var flareHighlight: UUID?

    private static let flareScrollID = "today.flare"

    var body: some View {
        ZStack {
            CloveColors.background
                .edgesIgnoringSafeArea(.all)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(spacing: 8) {
                            DateNavigationHeader(
                                selectedDate: $viewModel.selectedDate,
                                isFocused: selectedSurface == .checkIn ? focusedCheckIn : nil,
                                onToggleFocus: selectedSurface == .checkIn ? {
                                    withAnimation(.easeInOut(duration: 0.2)) { focusedCheckIn.toggle() }
                                } : nil,
                                onDateChange: handleDateChange
                            )

                            if pacingPlansEnabled {
                                surfacePicker
                            }

                            if focusedCheckIn, selectedSurface == .checkIn, viewModel.hasLoadedData {
                                FocusedCheckInBar(hiddenCount: unfocusedItems.count - visibleItems.count) {
                                    withAnimation(.easeInOut(duration: 0.2)) { focusedCheckIn = false }
                                }
                                .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }

                        if selectedSurface == .plans, pacingPlansEnabled {
                            PacingPlanTracker(date: viewModel.selectedDate) {
                                refreshPlanCount()
                            }
                            .padding(CloveSpacing.medium)
                            .background(
                                CloveColors.card,
                                in: RoundedRectangle(cornerRadius: CloveCorners.medium)
                            )
                        } else {
                            checkInContent
                        }
                    }
                    .padding()
                }
                .task(id: flareFocusRequest) {
                    guard flareFocusRequest != nil else { return }
                    await scrollToFlare(using: proxy)
                }
                .padding(.vertical)
                .overlay(alignment: .bottom) {
                    if selectedSurface == .checkIn, viewModel.hasLoadedData, viewModel.saveState != .saved {
                        DailySaveStatusView(
                            state: viewModel.saveState,
                            onRetry: viewModel.retrySave
                        )
                        .padding(.horizontal, CloveSpacing.medium)
                        .padding(.bottom, CloveSpacing.small)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(viewModel.saveState == .failed)
                        .zIndex(10)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: viewModel.saveState)
            }
        }
        .onAppear {
#if DEBUG
            if !debugForcedTipID.isEmpty { selectedSurface = .checkIn }
#endif
            layoutPreferences = .load()
            viewModel.load()
            refreshPlanCount()
            handlePendingTipDestination()
            if TutorialManager.shared.startTutorial(Tutorials.TodayView) == .Failure {
                print("Tutorial [TodayView] Failed to Start")
            }
        }
        .onDisappear {
            viewModel.flushPendingChanges(showFailureFeedback: true)
        }
        .onChange(of: navigationCoordinator.targetDate) { _, newDate in
            if let targetDate = newDate {
#if DEBUG
                if !debugForcedTipID.isEmpty { selectedSurface = .checkIn }
#endif
                viewModel.loadLogData(for: targetDate)
                refreshPlanCount(for: targetDate)
                navigationCoordinator.clearTargetDate()
            }
        }
        .onChange(of: navigationCoordinator.pendingTipDestination) { _, _ in
            handlePendingTipDestination()
        }
        .onChange(of: pacingPlansEnabled) { _, isEnabled in
            if !isEnabled { selectedSurface = .checkIn }
            refreshPlanCount()
        }
        .onChange(of: viewModel.logData.mood) { _, _ in viewModel.scheduleAutoSave(for: .mood) }
        .onChange(of: viewModel.logData.painLevel) { _, _ in viewModel.scheduleAutoSave(for: .painLevel) }
        .onChange(of: viewModel.logData.energyLevel) { _, _ in viewModel.scheduleAutoSave(for: .energyLevel) }
        .onChange(of: viewModel.logData.isFlareDay) { _, _ in viewModel.scheduleAutoSave(for: .isFlareDay) }
        .onChange(of: viewModel.logData.weather) { _, _ in viewModel.scheduleAutoSave(for: .weather) }
        .onChange(of: viewModel.logData.notes) { _, _ in viewModel.scheduleAutoSave(for: .notes) }
        .onChange(of: viewModel.logData.medicationAdherence) { _, _ in viewModel.scheduleAutoSave(for: .medicationAdherence) }
        .onChange(of: viewModel.logData.symptomRatings) { _, _ in viewModel.scheduleAutoSave(for: .symptomRatings) }
        .sheet(isPresented: $showEditSymptoms) {
            EditSymptomsSheet(
                trackedSymptoms: viewModel.trackedSymptoms,
                refresh: viewModel.loadTrackedSymptoms
            )
        }
        .sheet(isPresented: $showWeatherSelection) {
            WeatherSelectionSheet(selectedWeather: $viewModel.logData.weather)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showNotesEntry) {
            NotesEntrySheet(
                notes: $viewModel.logData.notes,
                date: viewModel.selectedDate
            )
        }
        .sheet(isPresented: $showCycleEntry) {
            CycleEntrySheet(
                date: viewModel.selectedDate,
                existingEntry: viewModel.cycleEntry,
                preset: cycleEntryPreset
            ) {
                viewModel.loadCycleEntry(for: viewModel.selectedDate)
                cycleEntryPreset = nil
            }
            .onDisappear { cycleEntryPreset = nil }
        }
    }

    @ViewBuilder
    private var checkInContent: some View {
        if let error = viewModel.loadError {
            RepositoryErrorView(error: error, onRetry: viewModel.retryLoad)
        }

        if viewModel.hasLoadedData {
            // Yesterday's Summary stays out of the way during a focused check-in.
            if !focusedCheckIn, viewModel.yesterdayLog != nil
                && Calendar.current.isDateInToday(viewModel.selectedDate)
            {
                YesterdaySummary(
                    yesterdayLog: viewModel.yesterdayLog,
                    settings: viewModel.settings
                )
            }

            ForEach(visibleItems) { item in
                itemContainer(item)
            }

            if let tip = currentTip {
                TipCard(tip: tip, first: tipStore.isFirst(tip), show: {
                    tipStore.set(.retired, for: tip)
                    clearDebugTipOverride()
                    tipRevision += 1
                    TipActions.open(tip.destination)
                }, notNow: {
                    tipStore.set(.notNow(until: Date().addingTimeInterval(30 * 86400)), for: tip)
                    clearDebugTipOverride()
                    tipRevision += 1
                }, retire: {
                    tipStore.set(.retired, for: tip)
                    clearDebugTipOverride()
                    tipRevision += 1
                }, turnOff: {
                    tipStore.turnOff()
                    clearDebugTipOverride()
                    tipRevision += 1
                })
                .onAppear {
#if DEBUG
                    if debugIgnoreTipGates || !debugForcedTipID.isEmpty { return }
#endif
                    guard !hasPresentedSheet else { return }
                    tipStore.shown(tip, now: Date())
                    tipRevision += 1
                }
            }

            if visibleItems.isEmpty {
                VStack(spacing: CloveSpacing.small) {
                    Image(systemName: focusedCheckIn ? "scope" : "rectangle.3.group")
                        .font(.title2)
                        .foregroundStyle(Theme.shared.accent)
                    Text(focusedCheckIn ? "No essentials are enabled" : "No Today modules are visible")
                        .font(.headline)
                    Text(focusedCheckIn
                         ? "Mark enabled modules as Essential in Arrange Today, or return to the full check-in."
                         : "You can restore modules from Settings → Tracking & Logging → Arrange Today.")
                        .font(.caption)
                        .foregroundStyle(CloveColors.secondaryText)
                        .multilineTextAlignment(.center)
                    if focusedCheckIn {
                        Button("Show all modules") { focusedCheckIn = false }
                            .buttonStyle(.bordered)
                            .tint(Theme.shared.accent)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(CloveSpacing.large)
                .background(CloveColors.card, in: RoundedRectangle(cornerRadius: CloveCorners.medium))
            }
        } else if viewModel.loadError == nil {
            ProgressView("Loading your health data...")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        }
    }

    private var currentTip: Tip? {
        _ = tipRevision
        _ = tipsEnabled
        let now = Date()
#if DEBUG
        if let forced = TipCatalog.all.first(where: { $0.id == debugForcedTipID }) { return forced }
#endif
        guard let context = tipStore.context(
            now: now,
            viewingToday: Calendar.current.isDateInToday(viewModel.selectedDate),
            flareToday: viewModel.logData.isFlareDay,
            popupOpen: hasPresentedSheet || focusedCheckIn || showEditSymptoms || showQuickAddSymptomSheet || showWeatherSelection || showNotesEntry || showCycleEntry || PopupManager.shared.currentPopup != nil || TutorialManager.shared.open,
            settings: viewModel.settings,
            layout: layoutPreferences
        ) else { return nil }
#if DEBUG
        return TipDebugOverrides.select(now: now, context: context, active: true, ignoreGates: debugIgnoreTipGates)
#else
        return TipScheduler.nextTip(now: now, context: context)
#endif
    }

    private func clearDebugTipOverride() {
#if DEBUG
        debugForcedTipID = ""
#endif
    }

    private var hasPresentedSheet: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter(\.isKeyWindow)
            .contains { $0.rootViewController?.presentedViewController != nil }
    }

    private var surfacePicker: some View {
        HStack(spacing: 2) {
            surfaceButton(.checkIn, title: "Check-in", icon: "checkmark.circle")
            surfaceButton(.plans, title: "Plans", icon: "leaf", count: unfinishedPlanCount)
        }
        .padding(2)
        .background(CloveColors.card.opacity(0.7), in: Capsule())
        .overlay {
            Capsule().stroke(CloveColors.secondaryText.opacity(0.1), lineWidth: 1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today view")
    }

    private func surfaceButton(
        _ surface: TodaySurface,
        title: String,
        icon: String,
        count: Int? = nil
    ) -> some View {
        let isSelected = selectedSurface == surface
        return Button {
            guard selectedSurface != surface else { return }
            withAnimation(.easeInOut(duration: 0.18)) { selectedSurface = surface }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .padding(.horizontal, 5)
                        .frame(minHeight: 17)
                        .background(Theme.shared.accent.opacity(isSelected ? 0.16 : 0.09), in: Capsule())
                }
            }
            .foregroundStyle(isSelected ? Theme.shared.accent : CloveColors.secondaryText)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(
                isSelected ? Theme.shared.accent.opacity(0.11) : Color.clear,
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Finishes a tip that opened Today: the notes sheet, or a scroll to the flare toggle.
    private func handlePendingTipDestination() {
        let pending = navigationCoordinator.consumePendingTipDestination { destination in
            destination == .todayNotes || destination == .todayFlare
        }
        switch pending {
        case .todayNotes:
            selectedSurface = .checkIn
            showNotesEntry = true
        case .todayFlare:
            selectedSurface = .checkIn
            // Focused check-in may hide the toggle; show the full check-in so there is something to point at.
            if focusedCheckIn, !visibleItems.contains(.module(.flare)) {
                focusedCheckIn = false
            }
            flareFocusRequest = UUID()
        default:
            break
        }
    }

    /// Scrolls to and flashes the flare toggle. Only moves the view; `isFlareDay` is never written here.
    @MainActor
    private func scrollToFlare(using proxy: ScrollViewProxy) async {
        // Today may still be loading after a tab switch; give it a moment to render the module.
        for _ in 0..<20 where !viewModel.hasLoadedData {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, visibleItems.contains(.module(.flare)) else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            proxy.scrollTo(Self.flareScrollID, anchor: .center)
        }
        flareHighlight = UUID()
    }

    private func handleDateChange(_ date: Date) {
        viewModel.loadLogData(for: date)
        refreshPlanCount(for: date)
    }

    private func refreshPlanCount(for date: Date? = nil) {
        unfinishedPlanCount = PacingPlanRepo.shared.unfinishedCount(for: date ?? viewModel.selectedDate)
    }

    private var visibleItems: [TodayLayoutItem] {
        guard focusedCheckIn else { return unfocusedItems }
        return unfocusedItems.filter(layoutPreferences.isEssential)
    }

    /// Everything Today would show with focused check-in off.
    private var unfocusedItems: [TodayLayoutItem] {
        layoutPreferences.items(customMetricIDs: viewModel.customDefinitions.map(\.id)).filter { item in
            let enabled: Bool
            switch item {
            case .module(let module): enabled = moduleIsEnabled(module)
            case .customMetric(let id):
                enabled = viewModel.settings.trackCustomMetrics && viewModel.customDefinitions.contains {
                    $0.id == id && ($0.isActive || (!Calendar.current.isDateInToday(viewModel.selectedDate) && viewModel.customValues[id] != nil))
                }
            }
            return enabled && !layoutPreferences.isHidden(item)
        }
    }

    @ViewBuilder
    private func itemContainer(_ item: TodayLayoutItem) -> some View {
        switch item {
        case .module(let module):
            moduleContainer(module)
        case .customMetric(let id):
            if let definition = viewModel.customDefinitions.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 6) {
                    if focusedCheckIn, viewModel.customValues[id] == nil {
                        Label("Not answered yet", systemImage: "circle.dashed")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    CustomMetricTracker(viewModel: viewModel, definition: definition)
                }
            }
        }
    }

    @ViewBuilder
    private func moduleContainer(_ module: TodayModule) -> some View {
        if module == .flare {
            moduleContainerContent(module)
                .highlightFlash(token: flareHighlight, label: "Flare Day")
                .id(Self.flareScrollID)
        } else {
            moduleContainerContent(module)
        }
    }

    @ViewBuilder
    private func moduleContainerContent(_ module: TodayModule) -> some View {
        if layoutPreferences.collapsed.contains(module) {
            Button {
                layoutPreferences.collapsed.remove(module)
                layoutPreferences.save()
            } label: {
                HStack(spacing: CloveSpacing.small) {
                    Image(systemName: module.icon)
                        .foregroundStyle(Theme.shared.accent)
                        .frame(width: 30)
                    Text(module.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CloveColors.primaryText)
                    Spacer()
                    if needsEntry(module) == true {
                        Text("Needs entry")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption.bold())
                        .foregroundStyle(CloveColors.secondaryText)
                }
                .padding(CloveSpacing.medium)
                .background(CloveColors.card, in: RoundedRectangle(cornerRadius: CloveCorners.medium))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Expands \(module.title)")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if focusedCheckIn, needsEntry(module) == true {
                    Label("Not answered yet", systemImage: "circle.dashed")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                moduleContent(module)
            }
        }
    }

    @ViewBuilder
    private func moduleContent(_ module: TodayModule) -> some View {
        switch module {
        case .customMetrics:
            EmptyView()
        case .mood:
            TodayRatingInput(
                value: $viewModel.logData.mood,
                label: "Mood",
                icon: viewModel.currentMoodSymbol,
                isExpanded: .constant(true),
                isProminent: true
            )
        case .pain:
            TodayRatingInput(
                value: $viewModel.logData.painLevel,
                label: "Pain",
                icon: CloveSymbols.pain,
                isExpanded: ratingModuleExpansion(for: .pain)
            )
        case .energy:
            TodayRatingInput(
                value: $viewModel.logData.energyLevel,
                label: "Energy",
                icon: CloveSymbols.energy,
                isExpanded: ratingModuleExpansion(for: .energy)
            )
        case .sleep:
            SleepTracker(period: viewModel.logData.sleep, dayKey: LocalDayKey.make(for: viewModel.selectedDate)) { period in
                viewModel.logData.sleep = period
                viewModel.scheduleAutoSave(for: .sleep)
            }
        case .hydration:
            HydrationTracker(ounces: $viewModel.logData.waterIntake) { _ in viewModel.saveHydration() }
        case .symptoms:
            symptomsSection
        case .meals:
            FoodTracker(date: viewModel.selectedDate)
        case .plans:
            EmptyView()
        case .activities:
            ActivityTracker(date: viewModel.selectedDate)
        case .medications:
            TodayMedicationsSection(viewModel: viewModel)
        case .weather:
            weatherModule
        case .bowelMovements:
            BowelMovementTracker(date: viewModel.selectedDate)
        case .cycle:
            TodayCycleCard(
                date: viewModel.selectedDate,
                entry: viewModel.cycleEntry,
                cycleDay: viewModel.currentCycleDay,
                isPeriodActive: viewModel.isPeriodActive,
                onLog: { preset in
                    cycleEntryPreset = preset
                    showCycleEntry = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                },
                onDelete: viewModel.deleteCycleEntry,
                onHide: { hideModule(.cycle) }
            )
        case .notes:
            notesModule
        case .flare:
            flareModule
        }
    }

    private var weatherModule: some View {
        TodayActionRow(
            title: "Weather",
            icon: CloveSymbols.weather(for: viewModel.logData.weather),
            summary: viewModel.logData.weather ?? "Not logged",
            hasValue: viewModel.logData.weather != nil
        ) {
            showWeatherSelection = true
        }
    }

    private var notesModule: some View {
        TodayActionRow(
            title: "Notes",
            icon: CloveSymbols.notes,
            summary: notesSummaryText(),
            hasValue: viewModel.logData.notes?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        ) {
            showNotesEntry = true
        }
    }

    private var flareModule: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Label("Flare Day", systemImage: CloveSymbols.flare)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(CloveColors.primaryText)
                Spacer()
                CloveToggle(toggled: $viewModel.logData.isFlareDay, onColor: .error, handleColor: .card.opacity(0.6))
                    .accessibilityLabel("Flare day toggle")
                    .onChange(of: viewModel.logData.isFlareDay) { _, _ in
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
            }
            if viewModel.logData.isFlareDay {
                Text("Take care of yourself today")
                    .font(CloveFonts.small()).foregroundStyle(CloveColors.secondaryText).italic()
            }
        }
        .padding(CloveSpacing.medium)
        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: CloveCorners.medium))
    }

    private func moduleIsEnabled(_ module: TodayModule) -> Bool {
        switch module {
        case .customMetrics: false
        case .mood: viewModel.settings.trackMood
        case .pain: viewModel.settings.trackPain
        case .energy: viewModel.settings.trackEnergy
        case .hydration: viewModel.settings.trackHydration
        case .sleep: viewModel.settings.trackSleep
        case .symptoms: viewModel.settings.trackSymptoms
        case .meals: viewModel.settings.trackMeals
        case .plans: false
        case .activities: viewModel.settings.trackActivities
        case .medications: viewModel.settings.trackMeds
        case .weather: viewModel.settings.trackWeather
        case .bowelMovements: viewModel.settings.trackBowelMovements
        case .cycle: viewModel.settings.trackCycle
        case .notes: viewModel.settings.trackNotes
        case .flare: viewModel.settings.showFlareToggle
        }
    }

    private func needsEntry(_ module: TodayModule) -> Bool? {
        switch module {
        case .customMetrics: viewModel.customDefinitions.contains { $0.isActive && viewModel.customValues[$0.id] == nil }
        case .mood: viewModel.logData.mood == nil
        case .pain: viewModel.logData.painLevel == nil
        case .energy: viewModel.logData.energyLevel == nil
        case .hydration: viewModel.logData.waterIntake == 0
        case .sleep: viewModel.logData.sleep == nil
        case .symptoms: viewModel.logData.symptomRatings.contains { $0.ratingDouble == nil }
        case .medications: nil
        case .weather: viewModel.logData.weather == nil
        case .bowelMovements: viewModel.logData.bowelMovements.isEmpty
        case .cycle: viewModel.cycleEntry == nil
        case .notes: viewModel.logData.notes?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
        case .meals, .plans, .activities, .flare: nil
        }
    }

    private func hideModule(_ module: TodayModule) {
        withAnimation(.easeInOut(duration: 0.2)) {
            layoutPreferences.hidden.insert(module)
            layoutPreferences.save()
        }
    }

    private func ratingModuleExpansion(for module: TodayModule) -> Binding<Bool> {
        Binding(
            get: { expandedRatingModule == module },
            set: { isExpanded in
                withAnimation(.easeInOut(duration: 0.2)) {
                    expandedRatingModule = isExpanded ? module : nil
                }
            }
        )
    }

    private func symptomExpansion(for id: Int64) -> Binding<Bool> {
        Binding(
            get: { expandedSymptomID == id },
            set: { isExpanded in
                withAnimation(.easeInOut(duration: 0.2)) {
                    expandedSymptomID = isExpanded ? id : nil
                }
            }
        )
    }

    @ViewBuilder
    private var symptomsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: CloveSpacing.small) {
                Image(systemName: CloveSymbols.symptom)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.shared.accent)
                Text("Symptoms")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                Spacer()
                Menu {
                    Button("Choose tracked symptoms", systemImage: "checklist") {
                        showEditSymptoms = true
                    }
                    Button("Log another symptom", systemImage: "plus") {
                        showQuickAddSymptomSheet = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(CloveColors.secondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Symptom options")
            }

            ForEach(viewModel.logData.symptomRatings, id: \.symptomId) { symptomRating in
                if let index = viewModel.logData.symptomRatings.firstIndex(where: {
                    $0.symptomId == symptomRating.symptomId
                }) {
                    symptomRow(for: symptomRating, at: index)
                }
            }

            if viewModel.logData.symptomRatings.isEmpty {
                Button {
                    showEditSymptoms = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle")
                        Text("Choose symptoms to track")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.shared.accent)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }

            Button {
                showQuickAddSymptomSheet = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Label("Log another symptom", systemImage: "plus")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.shared.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            .buttonStyle(.plain)
        }
        .padding(CloveSpacing.medium)
        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: CloveCorners.medium))
        .sheet(isPresented: $showQuickAddSymptomSheet) {
            QuickAddSymptomSheet()
                .environment(viewModel)
        }
    }

    @ViewBuilder
    private func symptomRow(for symptomRating: SymptomRatingVM, at index: Int) -> some View {
        let isOneTimeSymptom = SymptomManager.shared.isOneTimeSymptom(
            id: symptomRating.symptomId,
            name: symptomRating.symptomName
        )
        let deleteAction: (() -> Void)? = isOneTimeSymptom
            ? { viewModel.logData.symptomRatings.remove(at: index) }
            : nil

        VStack(alignment: .leading, spacing: 6) {
            if isOneTimeSymptom {
                HStack(spacing: 8) {
                    Text("Today only")
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.shared.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.shared.accent.opacity(0.1), in: Capsule())
                    Spacer()
                    Button("Track every day") { promoteOneTimeSymptom(at: index) }
                        .font(.caption.bold())
                        .foregroundStyle(Theme.shared.accent)
                }
            }

            if symptomRating.isBinary {
                TodayBinarySymptomInput(
                    value: $viewModel.logData.symptomRatings[index].ratingDouble,
                    label: symptomRating.symptomName,
                    onDelete: deleteAction
                )
            } else {
                TodayRatingInput(
                    value: $viewModel.logData.symptomRatings[index].ratingDouble,
                    label: symptomRating.symptomName,
                    icon: nil,
                    isExpanded: symptomExpansion(for: symptomRating.symptomId),
                    isNested: true,
                    onDelete: deleteAction
                )
            }
        }
    }

    private func promoteOneTimeSymptom(at index: Int) {
        guard viewModel.logData.symptomRatings.indices.contains(index) else { return }
        let rating = viewModel.logData.symptomRatings[index]
        if let existing = viewModel.trackedSymptoms.first(where: {
            $0.name.caseInsensitiveCompare(rating.symptomName) == .orderedSame
        }), let id = existing.id {
            viewModel.logData.symptomRatings[index].symptomId = id
            return
        }
        let originalID = rating.symptomId
        SymptomManager.shared.addSymptom(name: rating.symptomName, isBinary: rating.isBinary) {
            viewModel.loadTrackedSymptoms()
            guard let id = viewModel.trackedSymptoms.first(where: {
                $0.name.caseInsensitiveCompare(rating.symptomName) == .orderedSame
            })?.id,
            let currentIndex = viewModel.logData.symptomRatings.firstIndex(where: { $0.symptomId == originalID }) else { return }
            viewModel.logData.symptomRatings[currentIndex].symptomId = id
        }
    }

    private func notesSummaryText() -> String {
        guard let notes = viewModel.logData.notes, !notes.isEmpty else {
            return "Tap to add notes"
        }

        // Show first 40 characters with ellipsis if longer
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedNotes.count <= 40 {
            return trimmedNotes
        } else {
            return String(trimmedNotes.prefix(40)) + "..."
        }
    }
}

struct TodayActionRow: View {
    let title: String
    let icon: String
    let summary: String
    let hasValue: Bool
    var tint: Color? = nil
    let action: () -> Void

    var body: some View {
        Button {
            action()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint ?? Theme.shared.accent)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(CloveColors.primaryText)
                Spacer(minLength: 10)
                Text(summary)
                    .font(.subheadline.weight(hasValue ? .semibold : .regular))
                    .foregroundStyle(hasValue ? CloveColors.primaryText : CloveColors.secondaryText)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(CloveColors.secondaryText)
            }
            .padding(CloveSpacing.medium)
            .background(CloveColors.card, in: RoundedRectangle(cornerRadius: CloveCorners.medium))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(summary)")
        .accessibilityHint("Double tap to edit")
    }
}

private struct TodayRatingInput: View {
    @Binding var value: Double?
    let label: String
    let icon: String?
    @Binding var isExpanded: Bool
    var isProminent = false
    var isNested = false
    var onDelete: (() -> Void)?

    @AppStorage(Constants.USE_SLIDER_INPUT) private var useSliderInput = true

    init(
        value: Binding<Double?>,
        label: String,
        icon: String?,
        isExpanded: Binding<Bool>,
        isProminent: Bool = false,
        isNested: Bool = false,
        onDelete: (() -> Void)? = nil
    ) {
        self._value = value
        self.label = label
        self.icon = icon
        self._isExpanded = isExpanded
        self.isProminent = isProminent
        self.isNested = isNested
        self.onDelete = onDelete
    }

    private var showsEditor: Bool { isProminent || isExpanded }

    var body: some View {
        VStack(spacing: 10) {
            Button {
                guard !isProminent else { return }
                isExpanded.toggle()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                HStack(spacing: 10) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.shared.accent)
                            .frame(width: 24)
                    }

                    Text(label)
                        .font(.system(size: isProminent ? 20 : 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(CloveColors.primaryText)

                    Spacer()

                    if let value {
                        Text("\(Int(value))")
                            .font(.system(size: isProminent ? 24 : 17, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.shared.accent)
                            .contentTransition(.numericText())
                    } else {
                        Text("Not logged")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                    }

                    if !isProminent {
                        Image(systemName: "chevron.down")
                            .font(.caption.bold())
                            .foregroundStyle(CloveColors.secondaryText)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(label), \(value.map { String(Int($0)) } ?? "not logged")")
            .accessibilityHint(isProminent ? "Rating control" : "Double tap to edit")

            if showsEditor {
                if value != nil {
                    HStack {
                        Button("Clear") { value = nil }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                        Spacer()
                        Button {
                            useSliderInput.toggle()
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Label(
                                useSliderInput ? "Use buttons" : "Use slider",
                                systemImage: useSliderInput ? "plusminus" : "slider.horizontal.3"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CloveColors.secondaryText)
                        }
                    }
                }

                if useSliderInput {
                    OptionalRatingSlider(value: $value, minValue: 0, maxValue: 10, step: 1)
                } else if value == nil {
                    Button {
                        value = 5
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    } label: {
                        Label("Add (label) rating", systemImage: "plus.circle.fill")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(Theme.shared.accent)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(
                                Theme.shared.accent.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: CloveCorners.medium)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Starts at 5, then lets you adjust with minus and plus buttons")
                } else {
                    PlusMinusControls(value: answeredValue, minValue: 0, maxValue: 10, step: 1, label: label)
                }
            }
        }
        .padding(isNested ? 12 : CloveSpacing.medium)
        .background(
            isNested ? CloveColors.background.opacity(0.55) : CloveColors.card,
            in: RoundedRectangle(cornerRadius: isNested ? CloveCorners.small : CloveCorners.medium)
        )
        .overlay(alignment: .topTrailing) {
            if let onDelete {
                Menu {
                    Button("Remove", systemImage: "trash", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.bold())
                        .foregroundStyle(CloveColors.secondaryText)
                        .frame(width: 36, height: 36)
                }
                .padding(.trailing, 4)
                .accessibilityLabel("More options for \(label)")
            }
        }
    }

    private var answeredValue: Binding<Double> {
        Binding(
            get: { value ?? 5 },
            set: { value = $0 }
        )
    }
}

private struct OptionalRatingSlider: View {
    @Binding var value: Double?
    let minValue: Int
    let maxValue: Int
    let step: Int

    @State private var isDragging = false
    @State private var lastFeedbackValue: Double?

    var body: some View {
        VStack(spacing: 4) {
            if value == nil {
                Text("Tap or drag to log")
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(CloveColors.secondaryText.opacity(0.16))
                        .frame(height: 8)

                    if let value {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Theme.shared.accent)
                            .frame(width: progressWidth(for: value, totalWidth: geometry.size.width), height: 8)

                        Circle()
                            .fill(Theme.shared.accent)
                            .frame(width: isDragging ? 28 : 24, height: isDragging ? 28 : 24)
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .shadow(color: .black.opacity(0.14), radius: 3, y: 1)
                            .position(
                                x: thumbPosition(for: value, totalWidth: geometry.size.width),
                                y: geometry.size.height / 2
                            )
                    }
                }
                .frame(height: 44)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            isDragging = true
                            let updated = rating(at: gesture.location.x, totalWidth: geometry.size.width)
                            if lastFeedbackValue != updated {
                                UISelectionFeedbackGenerator().selectionChanged()
                                lastFeedbackValue = updated
                            }
                            value = updated
                        }
                        .onEnded { _ in
                            isDragging = false
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                )
            }
            .frame(height: 44)

            HStack {
                Text("\(minValue)")
                Spacer()
                Text("\(maxValue)")
            }
            .font(CloveFonts.small())
            .foregroundStyle(CloveColors.secondaryText)
        }
        .accessibilityElement()
        .accessibilityLabel("Rating slider")
        .accessibilityValue(value.map { "\(Int($0)) out of \(maxValue)" } ?? "Not logged")
        .accessibilityAdjustableAction { direction in
            let current = value ?? Double((minValue + maxValue) / 2)
            let change = direction == .increment ? step : -step
            value = max(Double(minValue), min(Double(maxValue), current + Double(change)))
        }
    }

    private func rating(at xPosition: CGFloat, totalWidth: CGFloat) -> Double {
        guard totalWidth > 0 else { return Double(minValue) }
        let fraction = max(0, min(1, xPosition / totalWidth))
        let rawValue = Double(minValue) + Double(fraction) * Double(maxValue - minValue)
        return (rawValue / Double(step)).rounded() * Double(step)
    }

    private func progressWidth(for value: Double, totalWidth: CGFloat) -> CGFloat {
        totalWidth * CGFloat((value - Double(minValue)) / Double(maxValue - minValue))
    }

    private func thumbPosition(for value: Double, totalWidth: CGFloat) -> CGFloat {
        max(12, min(totalWidth - 12, progressWidth(for: value, totalWidth: totalWidth)))
    }
}

private struct TodayBinarySymptomInput: View {
    @Binding var value: Double?
    let label: String
    var onDelete: (() -> Void)?

    private var isNo: Bool { value == 0 }
    private var isYes: Bool { value.map { $0 > 0 } ?? false }

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(CloveColors.primaryText)
                .lineLimit(1)

            Spacer(minLength: 8)

            binaryButton(title: "No", icon: "xmark", isSelected: isNo, value: 0)
            binaryButton(title: "Yes", icon: "checkmark", isSelected: isYes, value: 10)

            if let onDelete {
                Menu {
                    Button("Remove", systemImage: "trash", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.bold())
                        .foregroundStyle(CloveColors.secondaryText)
                        .frame(width: 34, height: 36)
                }
                .accessibilityLabel("More options for \(label)")
            }
        }
        .padding(10)
        .background(CloveColors.background.opacity(0.55), in: RoundedRectangle(cornerRadius: CloveCorners.small))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(label), \(value == nil ? "not logged" : (isYes ? "yes" : "no"))")
    }

    private func binaryButton(
        title: String,
        icon: String,
        isSelected: Bool,
        value newValue: Double
    ) -> some View {
        Button {
            value = isSelected ? nil : newValue
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isSelected ? "\(icon).circle.fill" : "\(icon).circle")
                Text(title)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(isSelected ? Theme.shared.accent : CloveColors.secondaryText)
            .frame(minWidth: 54, minHeight: 36)
            .background(
                isSelected ? Theme.shared.accent.opacity(0.12) : Color.clear,
                in: Capsule()
            )
            .overlay {
                Capsule().stroke(CloveColors.secondaryText.opacity(isSelected ? 0 : 0.15), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) for \(label)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DailySaveStatusView: View {
    let state: TodayViewModel.SaveState
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            statusIcon

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(statusColor)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
            }

            Spacer()

            if state == .failed {
                Button("Retry", action: onRetry)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 38)
                    .background(CloveColors.error, in: Capsule())
            }
        }
        .padding(.horizontal, CloveSpacing.medium)
        .padding(.vertical, 12)
        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: CloveCorners.medium))
        .overlay {
            RoundedRectangle(cornerRadius: CloveCorners.medium)
                .stroke(statusColor.opacity(0.55), lineWidth: 1.5)
        }
        .shadow(color: .black.opacity(0.14), radius: 10, x: 0, y: 4)
        .animation(.easeInOut(duration: 0.2), value: state)
        .accessibilityElement(children: state == .failed ? .contain : .combine)
    }

    @ViewBuilder
    private var statusIcon: some View {
        if state == .saving {
            ProgressView()
                .tint(statusColor)
                .frame(width: 22, height: 22)
        } else {
            Image(systemName: state == .saved ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(statusColor)
                .frame(width: 22, height: 22)
        }
    }

    private var title: String {
        switch state {
        case .saved: "Saved"
        case .saving: "Saving changes..."
        case .failed: "Changes not saved"
        }
    }

    private var detail: String {
        switch state {
        case .saved: "Changes save automatically"
        case .saving: "You can keep tracking while this finishes"
        case .failed: "Your changes are still here. Try again."
        }
    }

    private var statusColor: Color {
        switch state {
        case .saved: CloveColors.success
        case .saving: Theme.shared.accent
        case .failed: CloveColors.error
        }
    }
}

#Preview("All Features") {
    NavigationStack {
        TodayView(viewModel: TodayViewModel.preview(settings: .allEnabled))
    }
    .environment(NavigationCoordinator.shared)
    .previewScenario(.full)
}

#Preview("Minimal Features") {
    NavigationStack {
        TodayView(viewModel: TodayViewModel.preview(settings: .minimal))
    }
    .environment(NavigationCoordinator.shared)
    .previewScenario(.minimal)
}

/// Compact, always-visible reminder that focused check-in is filtering Today, with a one-tap exit.
private struct FocusedCheckInBar: View {
    let hiddenCount: Int
    let onShowAll: () -> Void

    private var detail: String {
        switch hiddenCount {
        case ..<1: "Showing essentials only"
        case 1: "1 tracker hidden"
        default: "\(hiddenCount) trackers hidden"
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "scope")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.shared.accent)

            (Text("Focused check-in")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(CloveColors.primaryText)
             + Text("  ·  \(detail)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(CloveColors.secondaryText))
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 4)

            Button(action: onShowAll) {
                Text("Show all")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.shared.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Theme.shared.accent.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show all trackers")
            .accessibilityHint("Turns off focused check-in")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Theme.shared.accent.opacity(0.08), in: Capsule())
        .overlay { Capsule().stroke(Theme.shared.accent.opacity(0.22), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}
