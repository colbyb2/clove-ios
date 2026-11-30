import SwiftUI

// MARK: - Models

struct ChangelogVersion: Identifiable {
    let id = UUID()
    let version: String
    let date: String
    let changes: [ChangelogItem]
}

struct ChangelogItem: Identifiable {
    let id = UUID()
    let type: ChangeType
    let description: String

    enum ChangeType {
        case new
        case improvement
        case bugfix

        var icon: String {
            switch self {
            case .new: return "sparkles"
            case .improvement: return "arrow.up.circle.fill"
            case .bugfix: return "wrench.and.screwdriver.fill"
            }
        }

        var color: Color {
            switch self {
            case .new: return .green
            case .improvement: return Theme.shared.accent
            case .bugfix: return .orange
            }
        }

        var label: String {
            switch self {
            case .new: return "New"
            case .improvement: return "Improved"
            case .bugfix: return "Fixed"
            }
        }
    }
}

// MARK: - Changelog Data

class ChangelogData {
    static let versions: [ChangelogVersion] = [
        ChangelogVersion(
            version: "1.8.0",
            date: "November 2026",
            changes: [
                ChangelogItem(type: .new, description: "Add custom daily metrics to your check-in and explore them in History and charts alongside your other tracked data."),
                ChangelogItem(type: .new, description: "Track bedtime and wake-up time to explore how sleep relates to symptoms, energy, and mood."),
                ChangelogItem(type: .new, description: "Log daily cycle observations and explore patterns with the new Cycle Insights beta."),
                ChangelogItem(type: .improvement, description: "Find settings faster with a flatter layout and on-device search."),
                ChangelogItem(type: .improvement, description: "Track medications directly on Today, arrange their order, and manage stopped medications while preserving past adherence."),
                ChangelogItem(type: .improvement, description: "Personalize the Today layout with individual metrics and a clearer focused check-in."),
                ChangelogItem(type: .improvement, description: "Use Clove backups to restore your data, with a clearer backup and restore flow. CSV import remains available for legacy data."),
                ChangelogItem(type: .bugfix, description: "Fixed CSV import of zero ratings and fields containing multiple lines, along with other reliability and interface issues.")
            ]
        ),
        ChangelogVersion(
            version: "1.7.0",
            date: "September 2026",
            changes: [
                ChangelogItem(type: .improvement, description: "Rebuilt Today around a calmer, faster check-in with less visual clutter, focused tracking, customizable layout, and rating controls that can use sliders or step buttons."),
                ChangelogItem(type: .new, description: "Added Gentle Plans—an optional, separate space for low-pressure daily intentions that never changes your tracked health data."),
                ChangelogItem(type: .improvement, description: "Redesigned History with a more informative calendar, metric heatmaps, monthly snapshots, compact day previews, and clearer full-day details."),
                ChangelogItem(type: .improvement, description: "Overhauled Search with structured filters, useful starting points, clearer results, and direct access to matching days."),
                ChangelogItem(type: .improvement, description: "Redesigned Metric Explorer with metric-aware charts, plain-language summaries, interactive selections, meaningful colors, and clearer data-quality explanations."),
                ChangelogItem(type: .improvement, description: "Reorganized Discover so the strongest findings appear first, with searchable connections, changes, trends, context, and personal baselines."),
                ChangelogItem(type: .improvement, description: "Simplified tracking coverage and cross-reference results so eligible days, missing data, timing, and statistical limitations are easier to understand."),
                ChangelogItem(type: .improvement, description: "Introduced a new onboarding experience with an animated welcome, quick feature and symptom setup, theme selection, and clearer privacy expectations."),
                ChangelogItem(type: .new, description: "Expanded in-app notifications with stacking, manual dismissal, persistent messages, and support for custom actions."),
                ChangelogItem(type: .improvement, description: "Streamlined tracker customization with instant saving, enabled-feature arrangement, improved symptom management, and more flexible reminders."),
                ChangelogItem(type: .new, description: "Added a detailed feedback form under Help & About so suggestions and problems are easier to share."),
                ChangelogItem(type: .bugfix, description: "Fixed analytics date ranges, metric selection, chart interaction, category editing, launch reliability, and numerous layout and accessibility issues throughout the app.")
            ]
        ),
        ChangelogVersion(
            version: "1.6.0",
            date: "July 2026",
            changes: [
                ChangelogItem(type: .new, description: "Added hydration tracking with quick-add amounts, automatic saving, daily goals, charts, History filters, and goal-based heatmaps."),
                ChangelogItem(type: .new, description: "Rebuilt Health Insights as a compact dashboard with dedicated screens for metrics, changes, discoveries, coverage, wellbeing, and comparisons."),
                ChangelogItem(type: .new, description: "Added richer metric analysis with trends, averages, medians, notable dates, data coverage, daily and aggregated charts, and previous-period comparisons."),
                ChangelogItem(type: .new, description: "Added custom time periods so any historical start and end dates can be explored across Insights and saved comparisons."),
                ChangelogItem(type: .new, description: "Added automatic discovery, personal baselines, context analysis, wellbeing snapshots, saved findings, feedback, and hypothesis tracking."),
                ChangelogItem(type: .improvement, description: "Redesigned correlation results with plain-language explanations, clearer scatter plots, timing analysis, coverage details, and saved comparisons."),
                ChangelogItem(type: .improvement, description: "Simplified statistical findings so relationship direction, strength, confidence, timing, and limitations are easier to understand."),
                ChangelogItem(type: .new, description: "Added debounced auto save for daily metrics, with an option in Settings to turn it off."),
                ChangelogItem(type: .improvement, description: "Meals, activities, bowel movements, and other daily entries can now be edited after they are added."),
                ChangelogItem(type: .improvement, description: "Redesigned symptom management with clear one-day versus daily tracking, compact management, and the ability to promote occasional symptoms to tracked symptoms."),
                ChangelogItem(type: .improvement, description: "Expanded History with hydration and bowel movement categories, including goal-based hydration and Bristol-type health heatmaps."),
                ChangelogItem(type: .improvement, description: "Reorganized Settings into focused submenus so tracking features, goals, Insights, appearance, alerts, data, and help are easier to find."),
                ChangelogItem(type: .improvement, description: "Improved cycle guidance, empty states, chart layouts, scrolling, and navigation throughout the app."),
                ChangelogItem(type: .bugfix, description: "Fixed missing bowel movement data in Metric Explorer and several chart, correlation, date-range, and small-screen layout issues.")
            ]
        ),
        ChangelogVersion(
            version: "1.5.0",
            date: "February 2026",
            changes: [
                ChangelogItem(type: .new, description: "In App Rating System"),
                ChangelogItem(type: .improvement, description: "Overhaul Meals and Activities Feature"),
                ChangelogItem(type: .new, description: "Cycle and Period Tracking Feature"),
                ChangelogItem(type: .improvement, description: "UI Improvements")
            ]
        ),
        ChangelogVersion(
            version: "1.4.0",
            date: "December 2025",
            changes: [
                ChangelogItem(type: .bugfix, description: "Fixed feature selection bug: Missing option."),
                ChangelogItem(type: .new, description: "Added expanded chart view, opens on tap."),
                ChangelogItem(type: .improvement, description: "Improved Toast System"),
                ChangelogItem(type: .improvement, description: "Bar chart appearance updated for better inference + legend added."),
                ChangelogItem(type: .improvement, description: "Small UI Enancements"),
                ChangelogItem(type: .new, description: "iOS 26 Support"),
                ChangelogItem(type: .new, description: "Added Search Tab"),
                ChangelogItem(type: .improvement, description: "Find all symptoms included inactive ones no longer being tracked."),
                ChangelogItem(type: .improvement, description: "Slider gestures modified to stop vertical scroll interference"),
                ChangelogItem(type: .new, description: "One time symptoms can be added, as well as a new rating scale Yes/No."),
                ChangelogItem(type: .improvement, description: "Revamped calendar UI."),
                ChangelogItem(type: .new, description: "Select recent metric in explorer."),
                ChangelogItem(type: .improvement, description: "Upgraded correlation view for better user experience."),
            ]
        )
    ]
}

// MARK: - Changelog View

struct ChangelogView: View {
    @State private var expandedVersions: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(spacing: CloveSpacing.large) {
                // Header
                VStack(spacing: CloveSpacing.small) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 48))
                        .foregroundStyle(Theme.shared.accent)

                    Text("What's New")
                        .font(.system(.title, design: .rounded).weight(.bold))
                        .foregroundStyle(CloveColors.primaryText)

                    Text("See what's changed in each version of Clove")
                        .font(CloveFonts.body())
                        .foregroundStyle(CloveColors.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, CloveSpacing.large)
                .padding(.horizontal, CloveSpacing.large)

                // Version list
                VStack(spacing: CloveSpacing.medium) {
                    ForEach(ChangelogData.versions) { version in
                        VersionCard(
                            version: version,
                            isExpanded: expandedVersions.contains(version.version)
                        ) {
                            toggleExpansion(for: version.version)
                        }
                    }
                }
                .padding(.horizontal, CloveSpacing.large)
                .padding(.bottom, CloveSpacing.large)
            }
        }
        .background(CloveColors.background)
        .navigationTitle("Changelog")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Auto-expand the first (most recent) version
            if let firstVersion = ChangelogData.versions.first {
                expandedVersions.insert(firstVersion.version)
            }
        }
    }

    private func toggleExpansion(for version: String) {
        if expandedVersions.contains(version) {
            expandedVersions.remove(version)
        } else {
            expandedVersions.insert(version)
        }
    }
}

// MARK: - Version Card

struct VersionCard: View {
    let version: ChangelogVersion
    let isExpanded: Bool
    let onTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Version header (always visible)
            Button(action: onTap) {
                HStack(spacing: CloveSpacing.medium) {
                    // Version badge
                    VStack(alignment: .leading, spacing: CloveSpacing.xsmall) {
                        Text("Version \(version.version)")
                            .font(.system(.title3, design: .rounded).weight(.bold))
                            .foregroundStyle(CloveColors.primaryText)

                        Text(version.date)
                            .font(CloveFonts.small())
                            .foregroundStyle(CloveColors.secondaryText)
                    }

                    Spacer()

                    // Expand/collapse indicator
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.shared.accent)
                }
                .padding(CloveSpacing.large)
            }
            .buttonStyle(PlainButtonStyle())

            // Changes list (collapsible)
            if isExpanded {
                VStack(alignment: .leading, spacing: CloveSpacing.small) {
                    ForEach(version.changes) { change in
                        ChangeItemRow(item: change)
                    }
                }
                .padding(.horizontal, CloveSpacing.large)
                .padding(.bottom, CloveSpacing.large)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: CloveCorners.medium)
                .fill(CloveColors.card)
                .shadow(color: .black.opacity(0.03), radius: 4, x: 0, y: 2)
        )
    }
}

// MARK: - Change Item Row

struct ChangeItemRow: View {
    let item: ChangelogItem

    var body: some View {
        HStack(alignment: .top, spacing: CloveSpacing.small) {
            // Type indicator
            Image(systemName: item.type.icon)
                .font(.system(size: 14))
                .foregroundStyle(item.type.color)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: CloveSpacing.xsmall) {
                Text(item.type.label)
                    .font(CloveFonts.small())
                    .foregroundStyle(item.type.color)
                    .fontWeight(.semibold)

                Text(item.description)
                    .font(CloveFonts.body())
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, CloveSpacing.xsmall)
    }
}

// MARK: - Preview

#Preview {
    NavigationView {
        ChangelogView()
    }
}
