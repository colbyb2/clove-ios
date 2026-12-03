import SwiftUI

/// One row of the categorical "Distribution" chart.
struct CategoryDistributionRow: Identifiable, Equatable {
    let category: String
    let count: Int
    /// Share of all recorded observations, rounded to a whole percent (0 when nothing was recorded).
    let percentage: Int
    /// Bar length relative to the longest bar (0...1). The longest bar is always 1.
    let fraction: Double

    var id: String { category }

    var annotation: String { "\(count) · \(percentage)%" }

    var accessibilityDescription: String { "\(category): \(count), \(percentage) percent" }

    /// Builds display rows from raw category counts.
    ///
    /// - Bristol stool types are always shown as Type 1...7 (missing types are zero rows) so the scale reads in order.
    /// - Other categorical metrics are sorted by count (descending), then name.
    static func rows(from points: [AnalyticsCategoryPoint], bristolScale: Bool) -> [CategoryDistributionRow] {
        let current = points.filter { !$0.isPreviousPeriod }
        let ordered: [(category: String, count: Int)]
        if bristolScale {
            var counts: [String: Int] = [:]
            for point in current { counts[point.category, default: 0] += point.count }
            ordered = (1...7).map { ("Type \($0)", counts["Type \($0)"] ?? 0) }
        } else {
            ordered = current
                .map { ($0.category, $0.count) }
                .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        }
        let total = ordered.reduce(0) { $0 + $1.count }
        let maximum = ordered.map(\.count).max() ?? 0
        return ordered.map { item in
            CategoryDistributionRow(
                category: item.category,
                count: item.count,
                percentage: total > 0 ? Int((Double(item.count) / Double(total) * 100).rounded()) : 0,
                fraction: maximum > 0 ? Double(item.count) / Double(maximum) : 0
            )
        }
    }
}

/// Horizontal bar distribution drawn as plain rows (label column, bar, trailing count/percent),
/// so every label is laid out in the same row as its own bar regardless of Dynamic Type or category count.
struct CategoryDistributionChart: View {
    let rows: [CategoryDistributionRow]
    let barColor: (String) -> Color

    @ScaledMetric(relativeTo: .caption) private var rowHeight: CGFloat = 28
    @ScaledMetric(relativeTo: .caption) private var labelWidth: CGFloat = 64
    @ScaledMetric(relativeTo: .caption) private var annotationReserve: CGFloat = 84
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows) { row in
                HStack(spacing: CloveSpacing.small) {
                    Text(row.category)
                        .font(.caption)
                        .foregroundStyle(CloveColors.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: labelWidth, alignment: .leading)

                    GeometryReader { proxy in
                        let maxBar = max(0, proxy.size.width - annotationReserve)
                        let barWidth = row.count > 0 ? max(6, maxBar * row.fraction) : 0
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(barColor(row.category))
                                .frame(width: barWidth, height: min(18, rowHeight * 0.6))
                            Text(row.annotation)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(CloveColors.secondaryText)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                    }
                    .frame(height: rowHeight)
                }
                .frame(minHeight: rowHeight)
            }
            Text("Recorded observations")
                .font(.caption)
                .foregroundStyle(CloveColors.secondaryText)
                .padding(.top, 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Distribution")
        .accessibilityValue(rows.map(\.accessibilityDescription).joined(separator: ". "))
    }
}
