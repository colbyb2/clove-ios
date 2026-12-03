import XCTest
@testable import Clove

final class CategoryDistributionRowTests: XCTestCase {
    private func point(_ category: String, _ count: Int, previous: Bool = false) -> AnalyticsCategoryPoint {
        AnalyticsCategoryPoint(category: category, count: count, isPreviousPeriod: previous)
    }

    func testBristolRowsAlwaysCoverTypesOneThroughSevenInOrderWithZeroRows() {
        let rows = CategoryDistributionRow.rows(
            from: [point("Type 2", 1), point("Type 3", 11), point("Type 4", 14), point("Type 5", 1)],
            bristolScale: true
        )
        XCTAssertEqual(rows.map(\.category), (1...7).map { "Type \($0)" })
        XCTAssertEqual(rows.map(\.count), [0, 1, 11, 14, 1, 0, 0])
        XCTAssertEqual(rows.map(\.annotation), ["0 · 0%", "1 · 4%", "11 · 41%", "14 · 52%", "1 · 4%", "0 · 0%", "0 · 0%"])
    }

    func testLongestBarIsTheMostCommonCategoryAndMatchesSummaryMode() throws {
        let rows = CategoryDistributionRow.rows(from: [point("Type 3", 11), point("Type 4", 14)], bristolScale: true)
        let longest = try XCTUnwrap(rows.max { $0.fraction < $1.fraction })
        XCTAssertEqual(longest.category, "Type 4")
        XCTAssertEqual(longest.fraction, 1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(rows.first { $0.category == "Type 3" }).fraction, 11.0 / 14.0, accuracy: 1e-9)

        let interval = DateInterval(start: AnalyticsTestDates.date(2026, 7, 1), end: AnalyticsTestDates.date(2026, 7, 4))
        let observations = [
            MetricDistributionBucket(value: "3", count: 11),
            MetricDistributionBucket(value: "4", count: 14)
        ]
        let data = Self.dataset(definition: MetricCatalog.bristolStoolType, interval: interval, value: .distribution(observations))
        let result = AnalyticsChartPipeline(calendar: AnalyticsTestDates.calendar)
            .build(definition: MetricCatalog.bristolStoolType, dataset: data, granularity: .daily)
        let pipelineRows = CategoryDistributionRow.rows(from: result.categories, bristolScale: true)
        XCTAssertEqual(pipelineRows.first { $0.count == 14 }?.category, "Type 4")
        guard case .categorical(_, let mode)? = result.summary.value else { return XCTFail("Expected categorical summary") }
        XCTAssertEqual(mode, "Type 4")
    }

    func testGenericCategoriesSortByCountThenNameAndIgnorePreviousPeriod() {
        let rows = CategoryDistributionRow.rows(
            from: [point("Rainy", 2), point("Sunny", 5), point("Cloudy", 2), point("Snow", 9, previous: true)],
            bristolScale: false
        )
        XCTAssertEqual(rows.map(\.category), ["Sunny", "Cloudy", "Rainy"])
        XCTAssertEqual(rows.map(\.percentage), [56, 22, 22])
    }

    func testEmptyAndManyCategoriesDoNotDivideByZeroOrDropRows() {
        let empty = CategoryDistributionRow.rows(from: [], bristolScale: true)
        XCTAssertEqual(empty.count, 7)
        XCTAssertTrue(empty.allSatisfy { $0.count == 0 && $0.percentage == 0 && $0.fraction == 0 })
        XCTAssertTrue(CategoryDistributionRow.rows(from: [], bristolScale: false).isEmpty)

        let many = CategoryDistributionRow.rows(from: (1...12).map { point("Cat \($0)", $0) }, bristolScale: false)
        XCTAssertEqual(many.count, 12)
        XCTAssertEqual(many.first?.category, "Cat 12")
    }

    private static func dataset(definition: MetricDefinition, interval: DateInterval, value: MetricObservedValue) -> AnalyticsDataset {
        let observation = MetricObservation(
            metricID: definition.id,
            timestamp: interval.start,
            day: interval.start,
            state: .observed(value),
            source: MetricSourceReference(kind: .dailyLog, recordID: "fixture-0")
        )
        let coverage = MetricCoverage(
            metricID: definition.id,
            interval: interval,
            possibleDayCount: 3,
            sourceDayCount: 1,
            observedCount: 1,
            missingCount: 0,
            explicitNoneCount: 0,
            notApplicableCount: 0,
            firstObservation: observation.timestamp,
            lastObservation: observation.timestamp
        )
        return AnalyticsDataset(
            interval: interval,
            definitions: [definition],
            observations: [observation],
            rawEvents: [],
            coverage: [definition.id: coverage],
            metricAliases: [:],
            diagnostics: AnalyticsQueryDiagnostics(databaseReadCount: 0, statementCount: 0)
        )
    }
}
