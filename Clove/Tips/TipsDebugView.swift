#if DEBUG
import SwiftUI

enum TipDebugOverrides {
    static let forcedKey = "debug.tips.forcedID"
    static let ignoreKey = "debug.tips.ignoreGates"
    static let cursorKey = "debug.tips.cursor"

    static func select(now: Date, context: TipContext, active: Bool, ignoreGates: Bool, forcedID: String = "") -> Tip? {
        guard active else { return TipScheduler.nextTip(now: now, context: context) }
        if let forced = TipCatalog.all.first(where: { $0.id == forcedID }) { return forced }
        guard ignoreGates else { return TipScheduler.nextTip(now: now, context: context) }
        var adjusted = context
        adjusted.installDate = now.addingTimeInterval(-3 * 86400)
        adjusted.flareToday = false
        adjusted.popupOpen = false
        adjusted.lastRestoredAt = nil
        adjusted.lastShownAt = nil
        adjusted.shownTipID = nil
        adjusted.shownDay = nil
        return TipScheduler.nextTip(now: now, context: adjusted)
    }

    static func reasons(for tip: Tip, now: Date, context: TipContext) -> [String] {
        var result: [String] = []
        if !context.onboardingComplete { result.append("Onboarding incomplete") }
        if !context.tipsEnabled { result.append("Tips turned off") }
        if context.installDate.map({ now.timeIntervalSince($0) < 3 * 86400 }) ?? true { result.append("Install age under 3 days") }
        if !context.viewingToday { result.append("Viewing a past day") }
        if context.flareToday { result.append("Flare day") }
        if context.popupOpen { result.append("Popup or sheet open") }
        if context.lastRestoredAt.map({ now.timeIntervalSince($0) < 72 * 3600 }) ?? false { result.append("Restore within 72 hours") }
        if let id = context.shownTipID, let day = context.shownDay, Calendar.current.isDate(day, inSameDayAs: now) {
            if id != tip.id { result.append("Another tip already shown today") }
        } else if context.lastShownAt.map({ now.timeIntervalSince($0) < 3 * 86400 }) ?? false {
            result.append("New-tip cooldown")
        }
        if context.appVersion.compare(tip.minAppVersion, options: .numeric) == .orderedAscending { result.append("Requires app version \(tip.minAppVersion)") }
        if context.ineligible.contains(tip.eligibility) { result.append("Already used, enabled, or hidden (\(tip.eligibility))") }
        switch context.states[tip.id] {
        case .retired: result.append("Retired")
        case .notNow(let until) where now < until: result.append("Not now until \(until.formatted(date: .abbreviated, time: .shortened))")
        default: break
        }
        return result
    }

    static func nextEligible(now: Date, context: TipContext, after id: String?) -> Tip? {
        let eligible = TipCatalog.all.filter { tip in
            var adjusted = context
            adjusted.onboardingComplete = true
            adjusted.tipsEnabled = true
            adjusted.viewingToday = true
            adjusted.installDate = now.addingTimeInterval(-3 * 86400)
            adjusted.flareToday = false
            adjusted.popupOpen = false
            adjusted.lastRestoredAt = nil
            adjusted.lastShownAt = nil
            adjusted.shownTipID = nil
            adjusted.shownDay = nil
            return TipScheduler.nextTip(now: now, context: adjusted, catalog: [tip]) != nil
        }
        guard !eligible.isEmpty else { return nil }
        guard let id, let index = eligible.firstIndex(where: { $0.id == id }) else { return eligible[0] }
        return eligible[(index + 1) % eligible.count]
    }
}

struct TipsDebugView: View {
    @Environment(UserSettingsViewModel.self) private var settings
    @AppStorage(TipDebugOverrides.ignoreKey) private var ignoreGates = false
    @AppStorage(TipDebugOverrides.forcedKey) private var forcedID = ""
    @AppStorage(TipDebugOverrides.cursorKey) private var cursor = ""
    @State private var revision = 0
    private let store = TipStore()

    private var context: TipContext? {
        _ = revision
        let now = Date()
        return store.context(now: now, viewingToday: true,
            flareToday: LogsRepo.shared.getLogForDate(now)?.isFlareDay ?? false,
            popupOpen: PopupManager.shared.currentPopup != nil || TutorialManager.shared.open || UserDefaults.standard.bool(forKey: Constants.FOCUSED_CHECK_IN),
            settings: settings.settings, layout: .load())
    }

    var body: some View {
        Form {
            Section {
                Toggle("Ignore gates", isOn: $ignoreGates)
                Button("Next tip") {
                    guard let context, let tip = TipDebugOverrides.nextEligible(now: Date(), context: context, after: cursor) else { return }
                    cursor = tip.id
                    showOnToday(tip)
                }
                .disabled(context == nil)
                Button("Reset all tip state", role: .destructive) {
                    store.resetTipHistory()
                    forcedID = ""
                    cursor = ""
                    ignoreGates = false
                    revision += 1
                }
            } header: {
                Text("Controls")
            } footer: {
                Text("Status shows normal scheduling and assumes the Today date is selected. Ignore gates bypasses install age, cooldown, flare, restore and popup gates. Tip eligibility and the Show tips setting still apply. Previews do not record a new tip as shown.")
            }
            ForEach(TipCatalog.all) { tip in
                Section {
                    Text(tip.id).font(.caption.monospaced()).textSelection(.enabled)
                    Text(tip.body)
                    Text("Destination: \(destinationName(tip.destination))").font(.caption)
                    if let context {
                        let reasons = TipDebugOverrides.reasons(for: tip, now: Date(), context: context)
                        Text(reasons.isEmpty ? "Eligible" : "Blocked: " + reasons.joined(separator: "; "))
                            .font(.caption).foregroundStyle(reasons.isEmpty ? Color.green : Color.secondary)
                    } else {
                        Text("Eligibility unavailable: local data could not be read.").font(.caption)
                    }
                    Button("Show on Today now") { showOnToday(tip) }
                    Button("Show me") { TipActions.open(tip.destination) }
                }
            }
        }
        .navigationTitle("Tips (Debug)")
    }

    private func showOnToday(_ tip: Tip) {
        forcedID = tip.id
        NavigationCoordinator.shared.editDayInTodayView(date: Date())
    }

    private func destinationName(_ destination: TipDestination) -> String {
        switch destination {
        case .history: "History"
        case .search: "Search"
        case .insightsHypotheses: "Insights hypotheses"
        case .todayNotes: "Today notes"
        case .todayFlare: "Today flare"
        case .settingsSearch: "Settings search"
        case .settings(let id): "Settings: \(id)"
        }
    }
}
#endif
