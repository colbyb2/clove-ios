import Foundation

/// Where a Settings screen lives in the two-level tree.
enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case medications
    case arrangeToday
    case tracking
    case reminders
    case insights
    case yourData
    case appearance
    case privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .medications: "Medications"
        case .arrangeToday: "Arrange Today"
        case .tracking: "Tracking"
        case .reminders: "Reminders"
        case .insights: "Insights"
        case .yourData: "Your data"
        case .appearance: "Appearance"
        case .privacy: "Privacy & About"
        }
    }

    var sortIndex: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

/// A screen Settings can push. Search paths never contain more than two of these.
enum SettingsRoute: Hashable, CaseIterable {
    case medications
    case manageMedications
    case medicationHistory
    case arrangeToday
    case tracking
    case whatToTrack
    case symptoms
    case customMetrics
    case hydration
    case cycle
    case foods
    case activities
    case reminders
    case insights
    case insightsCustomization
    case yourData
    case restoreBackup
    case exportData
    case legacyCSVImport
    case appearance
    case theme
    case privacyAndAbout
    case tutorials
    case whatsNew

    /// Anchor flashed when opening this screen itself.
    var primaryAnchor: SettingsAnchor {
        switch self {
        case .medications: .medications
        case .manageMedications: .manageMedications
        case .medicationHistory: .medicationHistory
        case .arrangeToday: .arrangeToday
        case .tracking: .tracking
        case .whatToTrack: .whatToTrack
        case .symptoms: .symptoms
        case .customMetrics: .customMetrics
        case .hydration: .hydration
        case .cycle: .cycle
        case .foods: .foods
        case .activities: .activities
        case .reminders: .reminders
        case .insights: .insights
        case .insightsCustomization: .dashboardComplexity
        case .yourData: .yourData
        case .restoreBackup: .restoreBackup
        case .exportData: .exportData
        case .legacyCSVImport: .legacyCSVImport
        case .appearance: .appearance
        case .theme: .theme
        case .privacyAndAbout: .privacyAndAbout
        case .tutorials: .tutorials
        case .whatsNew: .whatsNew
        }
    }

    /// Anchors this screen can highlight. Secondary anchors mark a row on the screen.
    var highlightAnchors: Set<SettingsAnchor> {
        var anchors: Set<SettingsAnchor> = [primaryAnchor]
        switch self {
        case .medications:
            anchors.insert(.stoppedMedications)
        case .arrangeToday:
            anchors.insert(.focusedCheckIn)
        case .tracking:
            anchors.insert(.automaticSaving)
        case .whatToTrack:
            anchors.formUnion([.ratingControls, .gentlePlans])
        case .insights:
            anchors.insert(.localDiagnostics)
        case .yourData:
            anchors.insert(.backupData)
        case .privacyAndAbout:
            anchors.formUnion([.helpDocs, .feedback, .privacyPolicy, .terms, .version])
        default:
            break
        }
        return anchors
    }
}

/// The row or screen briefly marked after a search result is opened.
enum SettingsAnchor: String, Hashable, CaseIterable {
    case medications
    case manageMedications
    case medicationHistory
    case stoppedMedications
    case arrangeToday
    case focusedCheckIn
    case tracking
    case whatToTrack
    case symptoms
    case customMetrics
    case hydration
    case cycle
    case foods
    case activities
    case ratingControls
    case gentlePlans
    case automaticSaving
    case reminders
    case insights
    case dashboardComplexity
    case localDiagnostics
    case yourData
    case backupData
    case restoreBackup
    case exportData
    case legacyCSVImport
    case appearance
    case theme
    case privacyAndAbout
    case tutorials
    case whatsNew
    case helpDocs
    case feedback
    case privacyPolicy
    case terms
    case version
}

enum SettingsTint: String, Hashable {
    case blue, purple, pink, green, orange, red, accent, teal, yellow, gray, indigo
}

struct SettingsCatalogEntry: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let keywords: [String]
    let section: SettingsSection
    let icon: String
    let tint: SettingsTint
    let navigationPath: [SettingsRoute]
    let highlight: SettingsAnchor

    func matches(_ normalizedQuery: String) -> Bool {
        searchableFields.contains { SettingsSearch.matchesWordPrefix(normalizedQuery, in: $0) }
    }

    func rank(for normalizedQuery: String) -> Int {
        if SettingsSearch.matchesWordPrefix(normalizedQuery, in: title) { return 0 }
        if SettingsSearch.matchesWordPrefix(normalizedQuery, in: detail) { return 1 }
        return 2
    }

    private var searchableFields: [String] {
        [title, detail] + keywords
    }
}

struct SettingsSearchGroup: Identifiable, Equatable {
    var id: SettingsSection { section }
    let section: SettingsSection
    let entries: [SettingsCatalogEntry]
}

/// On-device Settings index. Titles, details, and synonyms are matched here.
enum SettingsCatalog {
    static let rootOrder = [
        "medications",
        "arrangeToday",
        "tracking",
        "reminders",
        "insights",
        "yourData",
        "appearance",
        "privacyAndAbout"
    ]

    static let entries: [SettingsCatalogEntry] = [
        make("medications", "Medications", "Manage medications and history",
             ["meds", "pills", "prn", "dose", "dosage", "medicine", "medicines", "medication", "prescriptions"],
             .medications, "pills.fill", .purple, [.medications], .medications),
        make("manageMedications", "Manage Medications", "Add, edit, or remove medications",
             ["add medication", "edit medication", "remove medication", "pills", "meds"],
             .medications, "pills.fill", .purple, [.manageMedications], .manageMedications),
        make("medicationHistory", "Medication History", "View medication changes over time",
             ["timeline", "medication history", "changes", "dose"],
             .medications, "clock.fill", .blue, [.medications, .medicationHistory], .medicationHistory),
        make(SettingsSearch.stoppedMedicationsEntryID, "Stopped medications", "Resume a medication and keep its history",
             ["stopped", "inactive", "discontinued", "resume", "paused"],
             .medications, "pause.circle.fill", .purple, [.medications], .stoppedMedications),
        make("arrangeToday", "Arrange Today", "Reorder trackers on Today",
             ["reorder", "order", "arrange", "layout", "drag"],
             .arrangeToday, "rectangle.3.group.fill", .accent, [.arrangeToday], .arrangeToday),
        make("focusedCheckIn", "Focused check-in", "Show only starred essentials",
             ["focus", "focused", "focus mode", "essential", "essentials", "check-in", "check in"],
             .arrangeToday, "scope", .accent, [.arrangeToday], .focusedCheckIn),
        make("tracking", "Tracking", "What you log each day",
             ["logging", "tracker", "track"],
             .tracking, "checklist", .blue, [.tracking], .tracking),
        make("whatToTrack", "What to Track", "Choose the features on Today",
             ["choose what to track", "features", "mood", "pain", "energy", "sleep", "meals", "weather", "bowel", "notes", "flare", "gentle plans", "pacing"],
             .tracking, "checklist", .blue, [.tracking, .whatToTrack], .whatToTrack),
        make("ratingControls", "Rating controls", "Sliders or buttons for numbered ratings",
             ["slider", "sliders", "buttons", "rating", "input method"],
             .tracking, "slider.horizontal.3", .blue, [.tracking, .whatToTrack], .ratingControls),
        make("gentlePlans", "Gentle Plans", "Keep an optional pacing list on Today",
             ["gentle plans", "pacing", "pacing plans", "plans", "plan", "to do", "todo", "energy budget"],
             .tracking, "leaf.fill", .teal, [.tracking, .whatToTrack], .gentlePlans),
        make("symptoms", "Tracked Symptoms", "Choose symptoms on your daily tracker",
             ["symptom", "symptoms", "tracked symptoms"],
             .tracking, "bandage.fill", .orange, [.tracking, .symptoms], .symptoms),
        make("customMetrics", "Custom Metrics", "Create and reorder daily measurements",
             ["custom metric", "custom metrics", "measurement", "measurements"],
             .tracking, "slider.horizontal.3", .purple, [.tracking, .customMetrics], .customMetrics),
        make("hydration", "Hydration", "Daily water goal and quick add",
             ["water", "drink", "drinks", "fluid", "fluids", "ounces", "milliliters", "goal"],
             .tracking, "drop.fill", .blue, [.tracking, .hydration], .hydration),
        make("cycle", "Cycle", "History and predictions",
             ["period", "flow", "menstrual", "menstruation", "cycle"],
             .tracking, "calendar", .red, [.tracking, .cycle], .cycle),
        make("foods", "Foods", "Saved foods and favorites",
             ["food", "foods", "meal", "meals", "favorites"],
             .tracking, "fork.knife", .green, [.tracking, .foods], .foods),
        make("activities", "Activities", "Saved activities and favorites",
             ["activity", "activities", "exercise", "workout"],
             .tracking, "figure.run", .blue, [.tracking, .activities], .activities),
        make("automaticSaving", "Automatic Saving", "Daily changes are kept automatically",
             ["autosave", "automatic saving"],
             .tracking, "checkmark.circle.fill", .green, [.tracking], .automaticSaving),
        make("reminders", "Reminders", "Daily logging notifications",
             ["notifications", "notification", "alerts", "alert", "alarm", "reminder", "bell"],
             .reminders, "bell.fill", .orange, [.reminders], .reminders),
        make("insights", "Insights", "Dashboard complexity and diagnostics",
             ["dashboard", "analytics", "charts", "insight", "statistics"],
             .insights, "sparkles", .purple, [.insights], .insights),
        make("dashboardComplexity", "Dashboard Complexity", "Choose which insight features appear",
             ["customize insights", "complexity", "overview", "correlations"],
             .insights, "slider.horizontal.3", .purple, [.insights, .insightsCustomization], .dashboardComplexity),
        make("localDiagnostics", "Local Diagnostics", "On-device reliability counters",
             ["diagnostics", "reliability", "local diagnostics"],
             .insights, "waveform.path.ecg", .purple, [.insights], .localDiagnostics),
        make("yourData", YourDataCopy.screenTitle, "Back up, restore, and export spreadsheets",
             ["backup", "back up", "csv", "clove", "json", "export", "import", "restore", "data", "save", "spreadsheet"],
             .yourData, "externaldrive.fill", .green, [.yourData], .yourData),
        make("backupData", YourDataCopy.backUpYourDataTitle, "Save a Clove backup",
             ["backup", "back up", "clove", "archive", "save", "full backup"],
             .yourData, "arrow.up.doc.fill", .accent, [.yourData], .backupData),
        make("restoreBackup", YourDataCopy.restoreFromBackupTitle, "Restore a Clove backup file",
             ["restore", "backup", "clove", "import", "csv", "json", "archive"],
             .yourData, "arrow.counterclockwise", .green, [.yourData, .restoreBackup], .restoreBackup),
        make("exportData", YourDataCopy.exportCSVTitle, "Spreadsheet for you or your doctor",
             ["export", "csv", "spreadsheet", "doctor", "share"],
             .yourData, "tablecells", .blue, [.yourData, .exportData], .exportData),
        make("legacyCSVImport", YourDataCopy.legacyCSVRestoreTitle, YourDataCopy.legacyCSVRestoreFooter,
             ["import", "restore", "csv", "older", "legacy"],
             .yourData, "doc.text", .gray, [.yourData, .legacyCSVImport], .legacyCSVImport),
        make("appearance", "Appearance", "Colors and theme",
             ["dark mode", "theme", "color", "colour", "appearance", "accent", "light mode", "tips", "hints"],
             .appearance, "paintpalette.fill", .pink, [.appearance], .appearance),
        make("showTips", "Show tips", "Turn tips on or off",
             ["tips", "hints", "tip", "hint"],
             .appearance, "lightbulb", .yellow, [.appearance], .appearance),
        make("theme", "Theme", "Accent color and contrast",
             ["color", "colour", "palette", "accent", "high contrast", "contrast"],
             .appearance, "paintpalette.fill", .pink, [.appearance, .theme], .theme),
        make("privacyAndAbout", "Privacy & About", "Tutorials, updates, and policies",
             ["privacy", "about", "help"],
             .privacy, "hand.raised.fill", .accent, [.privacyAndAbout], .privacyAndAbout),
        make("tutorials", "Tutorials", "Learn how to use Clove",
             ["tutorial", "tutorials", "help", "learn", "guide"],
             .privacy, "lightbulb.fill", .yellow, [.privacyAndAbout, .tutorials], .tutorials),
        make("whatsNew", "What's New", "Recent changes and improvements",
             ["changelog", "updates", "what's new", "release notes"],
             .privacy, "clock.arrow.circlepath", .blue, [.privacyAndAbout, .whatsNew], .whatsNew),
        make("helpDocs", "Help & Docs", "Guides and answers on the Clove website",
             ["help", "docs", "documentation", "guide", "guides", "how to", "support", "faq"],
             .privacy, "book.fill", .green, [.privacyAndAbout], .helpDocs),
        make("feedback", "Send Feedback", "Tell us what would make Clove better",
             ["feedback", "contact", "suggestion", "suggestions"],
             .privacy, "text.bubble.fill", .accent, [.privacyAndAbout], .feedback),
        make("privacyPolicy", "Privacy Policy", "How Clove handles your records",
             ["privacy policy", "privacy"],
             .privacy, "hand.raised.fill", .blue, [.privacyAndAbout], .privacyPolicy),
        make("terms", "Terms & Conditions", "Terms for using Clove",
             ["terms", "conditions", "legal"],
             .privacy, "doc.text.fill", .gray, [.privacyAndAbout], .terms),
        make("version", "Version", "App version and build",
             ["version", "build", "about"],
             .privacy, "info.circle.fill", .gray, [.privacyAndAbout], .version)
    ]

    static var rootEntries: [SettingsCatalogEntry] {
        rootOrder.compactMap { entry(id: $0) }
    }

    static var commonDestinations: [SettingsCatalogEntry] {
        ["medications", "arrangeToday", "tracking", "reminders", "yourData"].compactMap { entry(id: $0) }
    }

    static func entry(id: String) -> SettingsCatalogEntry? {
        byID[id]
    }

    private static let byID: [String: SettingsCatalogEntry] = {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
    }()

    private static func make(
        _ id: String,
        _ title: String,
        _ detail: String,
        _ keywords: [String],
        _ section: SettingsSection,
        _ icon: String,
        _ tint: SettingsTint,
        _ path: [SettingsRoute],
        _ highlight: SettingsAnchor
    ) -> SettingsCatalogEntry {
        SettingsCatalogEntry(
            id: id,
            title: title,
            detail: detail,
            keywords: keywords,
            section: section,
            icon: icon,
            tint: tint,
            navigationPath: path,
            highlight: highlight
        )
    }
}

enum SettingsSearch {
    static let stoppedMedicationsEntryID = "stoppedMedications"

    static func results(
        for query: String,
        in entries: [SettingsCatalogEntry] = SettingsCatalog.entries,
        includeStoppedMedications: Bool = false
    ) -> [SettingsCatalogEntry] {
        let needle = normalize(query)
        guard !needle.isEmpty else { return [] }
        let visible = includeStoppedMedications
            ? entries
            : entries.filter { $0.id != stoppedMedicationsEntryID }

        return visible
            .enumerated()
            .filter { _, entry in entry.matches(needle) }
            .sorted { lhs, rhs in
                let leftRank = lhs.element.rank(for: needle)
                let rightRank = rhs.element.rank(for: needle)
                if leftRank != rightRank { return leftRank < rightRank }
                if lhs.element.section != rhs.element.section {
                    return lhs.element.section.sortIndex < rhs.element.section.sortIndex
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    static func grouped(_ entries: [SettingsCatalogEntry]) -> [SettingsSearchGroup] {
        var order: [SettingsSection] = []
        var buckets: [SettingsSection: [SettingsCatalogEntry]] = [:]
        for entry in entries {
            if buckets[entry.section] == nil {
                order.append(entry.section)
            }
            buckets[entry.section, default: []].append(entry)
        }
        return order.map { SettingsSearchGroup(section: $0, entries: buckets[$0] ?? []) }
    }

    /// Case- and diacritic-insensitive, with surrounding and repeated whitespace collapsed.
    static func normalize(_ text: String) -> String {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        return folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Every word in the query must begin a word in `text`. "save" matches "save" and not "autosave" or "saving".
    static func matchesWordPrefix(_ normalizedQuery: String, in text: String) -> Bool {
        let queryWords = words(in: normalizedQuery)
        guard !queryWords.isEmpty else { return false }
        let haystack = words(in: text)
        return queryWords.allSatisfy { queryWord in
            haystack.contains { $0.hasPrefix(queryWord) }
        }
    }

    static func words(in text: String) -> [String] {
        normalize(text).split { character in
            character.isWhitespace || character == "-"
        }.map(String.init)
    }
}

/// Names every route so a catalog entry cannot point at a screen the app does not build.
enum SettingsDestinations {
    static func label(for route: SettingsRoute) -> String {
        switch route {
        case .medications: "Medications"
        case .manageMedications: "Manage Medications"
        case .medicationHistory: "Medication History"
        case .arrangeToday: "Arrange Today"
        case .tracking: "Tracking"
        case .whatToTrack: "What to Track"
        case .symptoms: "Tracked Symptoms"
        case .customMetrics: "Custom Metrics"
        case .hydration: "Hydration"
        case .cycle: "Cycle"
        case .foods: "Foods"
        case .activities: "Activities"
        case .reminders: "Reminders"
        case .insights: "Insights"
        case .insightsCustomization: "Dashboard Complexity"
        case .yourData: YourDataCopy.screenTitle
        case .restoreBackup: YourDataCopy.restoreFromBackupTitle
        case .exportData: YourDataCopy.exportCSVTitle
        case .legacyCSVImport: YourDataCopy.legacyCSVRestoreTitle
        case .appearance: "Appearance"
        case .theme: "Theme"
        case .privacyAndAbout: "Privacy & About"
        case .tutorials: "Tutorials"
        case .whatsNew: "What's New"
        }
    }
}
