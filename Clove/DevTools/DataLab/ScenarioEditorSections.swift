#if DEBUG
import SwiftUI
import UIKit

// MARK: - Timeline

struct TimelineSection: View {
    @Binding var scenario: DevScenario

    private let quickPicks: [(label: String, days: Int)] = [
        ("30d", 30), ("90d", 90), ("6mo", 180), ("1y", 365), ("2y", 730),
    ]

    var body: some View {
        DevGroup("Timeline", footer: "Days run from the start date through the end date, inclusive.") {
            lengthRow
            DataLabRow(icon: "flag.checkered", tint: .blue) {
                Text("Ends")
                    .font(.body)
                    .foregroundStyle(CloveColors.primaryText)
                Text(scenario.endsDaysAgo == 0 ? "Today" : "\(DataLabFormat.days(scenario.endsDaysAgo)) ago")
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
            } trailing: {
                Stepper("Ends", value: $scenario.endsDaysAgo, in: 0...365)
                    .labelsHidden()
            }
            DevSliderRow(
                title: "Logging rate",
                value: $scenario.loggingRate,
                caption: "Share of days that get a log."
            )
            DataLabRow(icon: "pause.circle.fill", tint: .orange) {
                Text("Logging gaps")
                    .font(.body)
                    .foregroundStyle(CloveColors.primaryText)
                Text("Multi-day breaks with no logs at all.")
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
            } trailing: {
                HStack(spacing: 8) {
                    Text("\(scenario.gapCount)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.shared.accent)
                    Stepper("Logging gaps", value: $scenario.gapCount, in: 0...12)
                        .labelsHidden()
                }
            }
            writeModeRow
        }
    }

    private var lengthRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Length")
                    .font(.body)
                    .foregroundStyle(CloveColors.primaryText)
                Spacer()
                Text(DataLabFormat.days(scenario.lengthDays))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.shared.accent)
                Stepper("Length", value: $scenario.lengthDays, in: 7...730)
                    .labelsHidden()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickPicks, id: \.days) { pick in
                        Button {
                            scenario.lengthDays = pick.days
                        } label: {
                            DevChip(title: pick.label, isSelected: scenario.lengthDays == pick.days)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(scenario.lengthDays == pick.days ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var writeModeRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Write mode")
                .font(.body)
                .foregroundStyle(CloveColors.primaryText)
            Picker("Write mode", selection: $scenario.writeMode) {
                ForEach(DevWriteMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Theme.shared.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(scenario.writeMode.explanation)
                .font(.caption)
                .foregroundStyle(CloveColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Health shape

struct HealthShapeSection: View {
    @Binding var scenario: DevScenario

    var body: some View {
        DevGroup("Health shape", footer: "Shapes the simulated person. Changes show up in the preview above.") {
            DevSliderRow(
                title: "Baseline",
                value: $scenario.baselineSeverity,
                caption: "0% feels great · 100% very unwell"
            )
            trendRow
            DevSliderRow(
                title: "Flares per month",
                value: $scenario.flaresPerMonth,
                range: 0...6,
                step: 0.5,
                format: DataLabFormat.flaresPerMonth
            )
            DataLabRow(icon: "timer", tint: .red) {
                Text("Flare length")
                    .font(.body)
                    .foregroundStyle(CloveColors.primaryText)
                Text("Average days per flare")
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
            } trailing: {
                HStack(spacing: 8) {
                    Text(DataLabFormat.days(scenario.flareLengthDays))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.shared.accent)
                    Stepper("Flare length", value: $scenario.flareLengthDays, in: 1...14)
                        .labelsHidden()
                }
            }
            DevSliderRow(
                title: "Flare intensity",
                value: $scenario.flareIntensity,
                caption: "How much worse a flare day feels."
            )
            DevSliderRow(
                title: "Weekly rhythm",
                value: $scenario.weeklyRhythm,
                caption: "How much better weekends run."
            )
            DevSliderRow(
                title: "Noise",
                value: $scenario.noise,
                caption: "Low is smooth lines. High is jagged."
            )
        }
    }

    private var trendRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Trend")
                .font(.subheadline.weight(.medium))
            Picker("Trend", selection: $scenario.trend) {
                ForEach(DevTrend.allCases) { trend in
                    Text(trend.title).tag(trend)
                }
            }
            .pickerStyle(.segmented)
            Text(trendCaption)
                .font(.caption)
                .foregroundStyle(CloveColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var trendCaption: String {
        switch scenario.trend {
        case .improving: "Gets better across the whole timeline."
        case .stable: "Hovers around the baseline."
        case .worsening: "Gets worse across the whole timeline."
        case .relapsing: "Improves for about 60% of the timeline, then relapses."
        }
    }
}

// MARK: - Tracking

struct TrackingSection: View {
    @Binding var scenario: DevScenario

    private let tiles: [TrackingTile] = [
        TrackingTile(title: "Mood", icon: "face.smiling.fill", tint: CloveColors.blue, keyPath: \.mood),
        TrackingTile(title: "Pain", icon: "bandage.fill", tint: CloveColors.red, keyPath: \.pain),
        TrackingTile(title: "Energy", icon: "battery.75percent", tint: CloveColors.green, keyPath: \.energy),
        TrackingTile(title: "Symptoms", icon: "list.bullet.clipboard.fill", tint: .purple, keyPath: \.symptoms),
        TrackingTile(title: "Medications", icon: "pills.fill", tint: .teal, keyPath: \.medications),
        TrackingTile(title: "Sleep", icon: "bed.double.fill", tint: .indigo, keyPath: \.sleep),
        TrackingTile(title: "Hydration", icon: "drop.fill", tint: .cyan, keyPath: \.hydration),
        TrackingTile(title: "Meals", icon: "fork.knife", tint: CloveColors.orange, keyPath: \.meals),
        TrackingTile(title: "Activities", icon: "figure.run", tint: .mint, keyPath: \.activities),
        TrackingTile(title: "Weather", icon: "cloud.sun.fill", tint: CloveColors.yellow, keyPath: \.weather),
        TrackingTile(title: "Notes", icon: "note.text", tint: .gray, keyPath: \.notes),
        TrackingTile(title: "Flare toggle", icon: "flame.fill", tint: .orange, keyPath: \.flareToggle),
        TrackingTile(title: "Bowel movements", icon: "leaf.fill", tint: .brown, keyPath: \.bowelMovements),
        TrackingTile(title: "Cycle", icon: "moon.circle.fill", tint: .pink, keyPath: \.cycle),
    ]

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DataLabHeader("Tracking")
            DevCard {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(tiles) { tile in
                        TrackingTileButton(
                            title: tile.title,
                            icon: tile.icon,
                            tint: tile.tint,
                            isOn: trackingBinding(tile.keyPath)
                        )
                    }
                }
            }
            Text("Turns the matching trackers on in the app and generates data for them.")
                .font(.caption)
                .foregroundStyle(CloveColors.secondaryText)
                .padding(.horizontal, 4)
        }
    }

    private func trackingBinding(_ keyPath: WritableKeyPath<DevTrackingOptions, Bool>) -> Binding<Bool> {
        Binding(
            get: { scenario.tracking[keyPath: keyPath] },
            set: { scenario.tracking[keyPath: keyPath] = $0 }
        )
    }
}

private struct TrackingTile: Identifiable {
    let title: String
    let icon: String
    let tint: Color
    let keyPath: WritableKeyPath<DevTrackingOptions, Bool>

    var id: String { title }
}

private struct TrackingTileButton: View {
    let title: String
    let icon: String
    let tint: Color
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isOn ? tint : CloveColors.secondaryText)
                    .frame(width: 32, height: 32)
                    .background((isOn ? tint : CloveColors.secondaryText).opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isOn ? CloveColors.primaryText : CloveColors.secondaryText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isOn ? tint.opacity(0.12) : CloveColors.secondaryText.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isOn ? tint.opacity(0.45) : CloveColors.secondaryText.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(DataLabPressStyle())
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

// MARK: - Seed

struct SeedSection: View {
    @Binding var scenario: DevScenario

    private var seedText: String {
        "0x" + String(scenario.seed, radix: 16, uppercase: true)
    }

    var body: some View {
        DevCard {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Seed")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CloveColors.primaryText)
                    Text(seedText)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(CloveColors.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contextMenu {
                            Button {
                                copySeed()
                            } label: {
                                Label("Copy seed", systemImage: "doc.on.doc")
                            }
                        }
                }
                Spacer(minLength: 8)
                Button {
                    copySeed()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.body.weight(.medium))
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Copy seed")
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                Button {
                    scenario.seed = UInt64.random(in: .min ... .max)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(Theme.shared.accent)
            }
            Text("Same settings and same seed give identical data.")
                .font(.caption)
                .foregroundStyle(CloveColors.secondaryText)
        }
    }

    private func copySeed() {
        UIPasteboard.general.string = seedText
    }
}
#endif
