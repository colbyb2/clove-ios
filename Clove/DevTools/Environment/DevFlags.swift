#if DEBUG
import SwiftUI

// MARK: - Flag catalog
//
// Every default below is the value the production code falls back to when the key is
// missing (`?? true`, `@AppStorage(...) = false`, `register(defaults:)`). "Reset" removes
// each key, so the app behaves exactly as on a fresh install.

/// Work the real Settings screen does when a flag changes, mirrored here.
enum DevFlagEffect: Equatable {
    case none
    /// Settings > Insights > Local Diagnostics also writes through `AnalyticsDiagnosticsRecorder`.
    case analyticsDiagnostics
}

struct DevFlag: Identifiable {
    let key: String
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let defaultValue: Bool
    var effect: DevFlagEffect = .none

    var id: String { key }
}

struct DevFlagGroup: Identifiable {
    let title: String
    let footer: String
    let flags: [DevFlag]

    var id: String { title }
}

enum DevFlagCatalog {
    static var groups: [DevFlagGroup] {
        [
            DevFlagGroup(
                title: "Insights",
                footer: "Insights engine off shows the enable prompt instead of the dashboard.",
                flags: [
                    DevFlag(key: Constants.UNIFIED_ANALYTICS_ENABLED, title: "Insights engine",
                            subtitle: "Unified analytics", icon: "chart.xyaxis.line", tint: .purple, defaultValue: true),
                    DevFlag(key: Constants.INSIGHTS_OVERVIEW_DASHBOARD, title: "Overview dashboard",
                            subtitle: "Summary cards at the top", icon: "square.grid.2x2", tint: .indigo, defaultValue: true),
                    DevFlag(key: Constants.INSIGHTS_SMART_INSIGHTS, title: "Smart insights",
                            subtitle: "Generated observations", icon: "sparkles", tint: .yellow, defaultValue: true),
                    DevFlag(key: Constants.INSIGHTS_METRIC_CHARTS, title: "Metric charts",
                            subtitle: "Per-metric trend charts", icon: "chart.line.uptrend.xyaxis", tint: .blue, defaultValue: true),
                    DevFlag(key: Constants.INSIGHTS_CORRELATIONS, title: "Correlations",
                            subtitle: "Relationships between metrics", icon: "point.3.connected.trianglepath.dotted", tint: .teal, defaultValue: true),
                    DevFlag(key: Constants.LOCAL_ANALYTICS_DIAGNOSTICS, title: "Local diagnostics",
                            subtitle: "Aggregate counters on this device", icon: "waveform.path.ecg", tint: .green,
                            defaultValue: true, effect: .analyticsDiagnostics),
                ]
            ),
            DevFlagGroup(
                title: "Today",
                footer: "Turn on Gentle plans to see the pacing list. The cycle flag only applies when no Today layout has been saved yet.",
                flags: [
                    DevFlag(key: Constants.FOCUSED_CHECK_IN, title: "Focused check-in",
                            subtitle: "Show only starred trackers", icon: "scope", tint: .orange, defaultValue: false),
                    DevFlag(key: Constants.PACING_PLANS_ENABLED, title: "Gentle plans",
                            subtitle: "Optional pacing list", icon: "leaf.fill", tint: .teal, defaultValue: false),
                    DevFlag(key: Constants.USE_SLIDER_INPUT, title: "Slider rating controls",
                            subtitle: "Off uses plus and minus buttons", icon: "slider.horizontal.3", tint: .blue, defaultValue: true),
                    DevFlag(key: Constants.SHOW_CYCLE_ON_TODAY, title: "Cycle on Today (legacy)",
                            subtitle: "Read only for a missing layout", icon: "drop.fill", tint: Color(hex: "ff6b9d"), defaultValue: true),
                    DevFlag(key: TipStore.enabledKey, title: "Show tips",
                            subtitle: "Tip cards on Today and Settings", icon: "lightbulb.fill", tint: .yellow, defaultValue: true),
                ]
            ),
            DevFlagGroup(
                title: "Other",
                footer: "",
                flags: [
                    DevFlag(key: Constants.HIDE_INACTIVE_METRICS, title: "Hide inactive metrics",
                            subtitle: "Metric Explorer hides metrics with no data", icon: "eye.slash", tint: .gray, defaultValue: false),
                    DevFlag(key: Constants.HYDRATION_GOAL_ENABLED, title: "Hydration goal",
                            subtitle: "Progress against a daily goal", icon: "target", tint: .cyan, defaultValue: true),
                ]
            ),
        ]
    }

    static var allFlags: [DevFlag] { groups.flatMap(\.flags) }
}

// MARK: - Sections

struct DevFlagsSections: View {
    var body: some View {
        ForEach(DevFlagCatalog.groups) { group in
            DevGroup(group.title, footer: group.footer.isEmpty ? nil : group.footer) {
                ForEach(group.flags) { flag in
                    DevFlagRow(flag: flag)
                }
            }
        }

        DevGroup("Maintenance") {
            DevActionRow(
                icon: "arrow.counterclockwise",
                tint: .orange,
                title: "Reset all flags to defaults",
                subtitle: "Removes each key so the app uses its built-in default",
                confirm: "Reset every feature flag on this screen to its default?"
            ) {
                resetAllFlags()
            }
        }
    }

    private func resetAllFlags() {
        for flag in DevFlagCatalog.allFlags {
            UserDefaults.standard.removeObject(forKey: flag.key)
        }
        DevMenu.shared.reloadApp()
        DevMenu.shared.notify("Flags reset to defaults", style: .info)
    }
}

/// One flag. Owns its `@AppStorage` so the row redraws when the value changes from anywhere.
private struct DevFlagRow: View {
    let flag: DevFlag
    @AppStorage private var isOn: Bool

    init(flag: DevFlag) {
        self.flag = flag
        _isOn = AppStorage(wrappedValue: flag.defaultValue, flag.key)
    }

    var body: some View {
        DevToggleRow(
            icon: flag.icon,
            tint: flag.tint,
            title: flag.title,
            subtitle: flag.subtitle,
            isOn: Binding(
                get: { isOn },
                set: { newValue in
                    isOn = newValue
                    // Only user-initiated changes run side effects. Reset handles its own.
                    if flag.effect == .analyticsDiagnostics {
                        AnalyticsDiagnosticsRecorder.shared.isEnabled = newValue
                    }
                    DevMenu.shared.reloadApp()
                }
            )
        )
    }
}
#endif
