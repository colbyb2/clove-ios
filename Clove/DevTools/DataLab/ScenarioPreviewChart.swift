#if DEBUG
import Charts
import SwiftUI

/// Live preview of a scenario: pain, mood and energy over time, with flare and unlogged
/// bands. Recomputes ~200 ms after the last edit so dragging a slider stays smooth.
struct ScenarioPreviewCard: View {
    let scenario: DevScenario

    @State private var model: PreviewModel?
    @State private var hasLoaded = false
    @State private var shown: Set<PreviewSeries> = Set(PreviewSeries.allCases)

    var body: some View {
        DevCard {
            VStack(alignment: .leading, spacing: 2) {
                Text("Preview")
                    .font(.headline)
                    .foregroundStyle(CloveColors.primaryText)
                Text("Simulated days. Updates as you edit.")
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
            }
            chartArea
            if let model {
                legend
                VStack(alignment: .leading, spacing: 8) {
                    Text(statsLine(for: model))
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(CloveColors.secondaryText)
                    bandKey
                }
            }
        }
        .task(id: scenario) {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            model = PreviewModel(days: ScenarioEngine.preview(scenario))
            hasLoaded = true
        }
    }

    // MARK: Chart

    @ViewBuilder
    private var chartArea: some View {
        if let model {
            Chart {
                ForEach(model.gapBands) { band in
                    RectangleMark(
                        xStart: .value("Start", band.start),
                        xEnd: .value("End", band.end),
                        yStart: .value("Floor", 0.0),
                        yEnd: .value("Ceiling", 10.0)
                    )
                    .foregroundStyle(CloveColors.secondaryText.opacity(0.05))
                }
                ForEach(model.flareBands) { band in
                    RectangleMark(
                        xStart: .value("Start", band.start),
                        xEnd: .value("End", band.end),
                        yStart: .value("Floor", 0.0),
                        yEnd: .value("Ceiling", 10.0)
                    )
                    .foregroundStyle(CloveColors.red.opacity(0.14))
                }
                ForEach(model.points.filter { shown.contains($0.series) }) { point in
                    LineMark(
                        x: .value("Day", point.date),
                        y: .value(point.series.title, point.value),
                        series: .value("Run", point.segment)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(point.series.color)
                }
            }
            .chartYScale(domain: 0.0...10.0)
            .chartYAxis {
                AxisMarks(position: .leading, values: .stride(by: 5.0)) { _ in
                    AxisGridLine().foregroundStyle(CloveColors.secondaryText.opacity(0.12))
                    AxisValueLabel()
                        .font(.caption2)
                        .foregroundStyle(CloveColors.secondaryText)
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(CloveColors.secondaryText.opacity(0.08))
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .font(.caption2)
                        .foregroundStyle(CloveColors.secondaryText)
                }
            }
            .chartLegend(.hidden)
            .frame(height: 170)
            .animation(.snappy, value: shown)
            .accessibilityLabel("Preview of simulated pain, mood and energy")
        } else if hasLoaded {
            VStack(spacing: 8) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.title2)
                Text("Preview unavailable")
                    .font(.subheadline.weight(.medium))
                Text("Generating still works. Only the preview is missing.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(CloveColors.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 170)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 170)
        }
    }

    // MARK: Legend and stats

    private var legend: some View {
        HStack(spacing: 8) {
            ForEach(PreviewSeries.allCases) { series in
                let isOn = shown.contains(series)
                Button {
                    if isOn { shown.remove(series) } else { shown.insert(series) }
                } label: {
                    DevChip(title: series.title, icon: isOn ? "checkmark" : nil, tint: series.color, isSelected: isOn)
                }
                .buttonStyle(.plain)
                .accessibilityValue(isOn ? "Shown" : "Hidden")
                .accessibilityHint("Toggles the \(series.title.lowercased()) line")
            }
            Spacer(minLength: 0)
        }
    }

    private var bandKey: some View {
        HStack(spacing: 14) {
            keySwatch(color: CloveColors.red.opacity(0.35), label: "Flare")
            keySwatch(color: CloveColors.secondaryText.opacity(0.15), label: "Not logged")
            Spacer(minLength: 0)
        }
        .font(.caption2)
        .foregroundStyle(CloveColors.secondaryText)
    }

    private func keySwatch(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 12, height: 10)
            Text(label)
        }
    }

    private func statsLine(for model: PreviewModel) -> String {
        let flares = model.flareBands.count
        let range = "\(model.first.formatted(.dateTime.month(.abbreviated).day())) – \(model.last.formatted(.dateTime.month(.abbreviated).day()))"
        return "≈ \(model.loggedCount) logged \(model.loggedCount == 1 ? "day" : "days") · \(flares) \(flares == 1 ? "flare" : "flares") · \(range)"
    }
}

// MARK: - Model

/// The three lines the preview can draw.
fileprivate enum PreviewSeries: String, CaseIterable, Identifiable {
    case pain
    case mood
    case energy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pain: "Pain"
        case .mood: "Mood"
        case .energy: "Energy"
        }
    }

    var color: Color {
        switch self {
        case .pain: CloveColors.red
        case .mood: CloveColors.blue
        case .energy: CloveColors.green
        }
    }

    func value(in day: DevPreviewDay) -> Double? {
        switch self {
        case .pain: day.pain
        case .mood: day.mood
        case .energy: day.energy
        }
    }
}

fileprivate struct PreviewPoint: Identifiable {
    let id: String
    let date: Date
    let value: Double
    let series: PreviewSeries
    /// Unbroken run of logged days. Each run is its own line, so unlogged days show as gaps.
    let segment: String
}

fileprivate struct PreviewBand: Identifiable {
    let id: Int
    let start: Date
    let end: Date
}

fileprivate struct PreviewModel {
    let points: [PreviewPoint]
    let flareBands: [PreviewBand]
    let gapBands: [PreviewBand]
    let loggedCount: Int
    let first: Date
    let last: Date

    init?(days: [DevPreviewDay]) {
        guard let firstDay = days.first, let lastDay = days.last else { return nil }

        var points: [PreviewPoint] = []
        var segmentCount: [PreviewSeries: Int] = [:]
        var startsNewSegment = Set(PreviewSeries.allCases)

        for day in days {
            guard day.logged else {
                startsNewSegment = Set(PreviewSeries.allCases)
                continue
            }
            for series in PreviewSeries.allCases {
                guard let value = series.value(in: day) else { continue }
                if startsNewSegment.contains(series) {
                    segmentCount[series, default: 0] += 1
                    startsNewSegment.remove(series)
                }
                points.append(PreviewPoint(
                    id: "\(series.rawValue)-\(day.dayKey)",
                    date: day.date,
                    value: value,
                    series: series,
                    segment: "\(series.rawValue)-\(segmentCount[series, default: 0])"
                ))
            }
        }

        self.points = points
        self.flareBands = Self.bands(in: days) { $0.isFlare }
        self.gapBands = Self.bands(in: days) { !$0.logged }
        self.loggedCount = days.filter(\.logged).count
        self.first = firstDay.date
        self.last = lastDay.date
    }

    /// Contiguous runs of days matching `matching`, widened by half a day on each side so
    /// bands sit centred on their day markers.
    private static func bands(in days: [DevPreviewDay], matching: (DevPreviewDay) -> Bool) -> [PreviewBand] {
        let halfDay: TimeInterval = 12 * 60 * 60
        var bands: [PreviewBand] = []
        var runStart: Date?
        var runEnd: Date?

        func close() {
            guard let start = runStart, let end = runEnd else { return }
            bands.append(PreviewBand(id: bands.count, start: start.addingTimeInterval(-halfDay), end: end.addingTimeInterval(halfDay)))
            runStart = nil
            runEnd = nil
        }

        for day in days {
            if matching(day) {
                if runStart == nil { runStart = day.date }
                runEnd = day.date
            } else {
                close()
            }
        }
        close()
        return bands
    }
}

#Preview {
    ScrollView {
        ScenarioPreviewCard(scenario: .default)
            .padding()
    }
    .background(CloveColors.background)
}
#endif
