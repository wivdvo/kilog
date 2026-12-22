import Foundation
import HealthKit
import Testing
@testable import kilog

@MainActor
struct HistorySeriesTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func run(_ day: Date, km: Double, minutes: Double = 30,
                     type: HKWorkoutActivityType = .running, id: UUID = UUID()) -> WorkoutSummary {
        WorkoutSummary(id: id, start: day.addingTimeInterval(7 * 3600), type: type,
                       distanceKm: km, duration: minutes * 60)
    }

    private func points(_ workouts: [WorkoutSummary], metric: HistoryMetric = .distance,
                        activity: ActivityMode = .run, interval: HistoryInterval,
                        from: Date, now: Date,
                        heartRates: [UUID: Double] = [:]) -> [HistoryPoint] {
        HistorySeries.points(workouts: workouts, heartRates: heartRates, metric: metric,
                             activity: activity, interval: interval,
                             from: from, to: now, calendar: Self.calendar)
    }

    @Test func weekBucketsStartOnMondayAndSumDistance() {
        let result = points([run(date(2026, 9, 21), km: 10), run(date(2026, 9, 27), km: 5),
                             run(date(2026, 9, 28), km: 8)],
                            interval: .week, from: date(2026, 9, 21), now: date(2026, 9, 30, 12))
        #expect(result.map(\.start) == [date(2026, 9, 21), date(2026, 9, 28)])
        #expect(result.map(\.value) == [15, 8])
        #expect(result.map(\.isPartial) == [false, true])
    }

    @Test func monthsPlotTotalsAndWeeklyRatesUseTheirLength() {
        let result = points([run(date(2026, 2, 10), km: 40), run(date(2026, 3, 10), km: 31)],
                            interval: .month, from: date(2026, 2, 1), now: date(2026, 4, 15))
        #expect(result.map(\.value) == [40, 31, 0])
        // February: 40 km over 4 weeks. March: 31 km over 31/7 weeks.
        #expect(HistoryMetric.distance.perWeek(result[0].value, days: result[0].days) == 10)
        #expect(abs(HistoryMetric.distance.perWeek(result[1].value, days: result[1].days)! - 7) < 1e-9)
    }

    @Test func partialBucketCountsDaysThroughToday() {
        let result = points([run(date(2026, 9, 2), km: 21)], interval: .month,
                            from: date(2026, 9, 1), now: date(2026, 9, 3, 12))
        // 21 km over Sep 1–3 is a 49 km/wk rate, not 21 km spread over all of September.
        #expect(result[0].days == 3)
        #expect(HistoryMetric.distance.perWeek(result[0].value, days: result[0].days) == 49)
    }

    @Test func averagesHaveNoWeeklyRate() {
        #expect(HistoryMetric.pace.perWeek(300, days: 14) == nil)
        #expect(HistoryMetric.longest.perWeek(21, days: 14) == nil)
    }

    @Test func twoWeekBucketsKeepFixedPairsWhateverTheRangeStart() {
        let workouts = [run(date(2026, 9, 8), km: 3), run(date(2026, 9, 15), km: 4),
                        run(date(2026, 9, 22), km: 5)]
        let now = date(2026, 9, 30, 12)
        let fromPairStart = points(workouts, interval: .twoWeeks, from: date(2026, 9, 7), now: now)
        let fromMidPair = points(workouts, interval: .twoWeeks, from: date(2026, 9, 14), now: now)
        // Pairs anchored at Monday 2001-01-01: Sep 7–20 and Sep 21–Oct 4.
        #expect(fromPairStart.map(\.start) == [date(2026, 9, 7), date(2026, 9, 21)])
        #expect(fromPairStart.map(\.value) == [7, 5])
        #expect(fromMidPair.map(\.start) == fromPairStart.map(\.start))
    }

    @Test func paceIsDistanceWeightedAndIgnoresHikes() {
        let workouts = [run(date(2026, 9, 21), km: 5, minutes: 20),
                        run(date(2026, 9, 22), km: 30, minutes: 180),
                        run(date(2026, 9, 23), km: 10, minutes: 150, type: .hiking)]
        let now = date(2026, 9, 30, 12)
        let pace = points(workouts, metric: .pace, interval: .week, from: date(2026, 9, 21), now: now)
        let distance = points(workouts, interval: .week, from: date(2026, 9, 21), now: now)
        // (20 + 180) min over 35 km, not the 5:00 /km mean of the two paces.
        #expect(abs(pace[0].value - 12_000.0 / 35) < 1e-9)
        #expect(distance[0].value == 45)
    }

    @Test func bikePaceMetricIsSpeed() {
        let ride = run(date(2026, 9, 21), km: 30, minutes: 60, type: .cycling)
        let result = points([ride], metric: .pace, activity: .bike, interval: .week,
                            from: date(2026, 9, 21), now: date(2026, 9, 30, 12))
        #expect(result[0].value == 30)
    }

    @Test func averagesLeaveGapsWhereAdditiveMetricsShowZero() {
        let workouts = [run(date(2026, 9, 7), km: 10, minutes: 50), run(date(2026, 9, 21), km: 10, minutes: 60)]
        let now = date(2026, 9, 27, 12)
        let from = date(2026, 9, 7)
        #expect(points(workouts, metric: .pace, interval: .week, from: from, now: now).map(\.start)
                == [date(2026, 9, 7), date(2026, 9, 21)])
        #expect(points(workouts, metric: .longest, interval: .week, from: from, now: now).count == 2)
        #expect(points(workouts, interval: .week, from: from, now: now).map(\.value) == [10, 0, 10])
    }

    @Test func emptyBucketsBreakTheLineIntoSegments() {
        let workouts = [run(date(2026, 9, 7), km: 10), run(date(2026, 9, 14), km: 10),
                        run(date(2026, 9, 28), km: 10)]
        let now = date(2026, 10, 1, 12)
        let pace = points(workouts, metric: .pace, interval: .week, from: date(2026, 9, 7), now: now)
        let distance = points(workouts, interval: .week, from: date(2026, 9, 7), now: now)
        #expect(pace.map(\.segment) == [0, 0, 1])
        #expect(Set(distance.map(\.segment)) == [0])
    }

    @Test func heartRateIsDurationWeightedOverRunsThatHaveIt() {
        let long = run(date(2026, 9, 21), km: 12, minutes: 60)
        let short = run(date(2026, 9, 22), km: 6, minutes: 30)
        let noHR = run(date(2026, 9, 23), km: 6, minutes: 30)
        let hike = run(date(2026, 9, 24), km: 8, minutes: 120, type: .hiking)
        let result = points([long, short, noHR, hike], metric: .heartRate, interval: .week,
                            from: date(2026, 9, 21), now: date(2026, 9, 30, 12),
                            heartRates: [long.id: 150, short.id: 180, hike.id: 100])
        #expect(result.map(\.value) == [160])
    }

    @Test func longestPicksTheLongestRunInTheBucket() {
        let result = points([run(date(2026, 9, 21), km: 8), run(date(2026, 9, 26), km: 21)],
                            metric: .longest, interval: .week,
                            from: date(2026, 9, 21), now: date(2026, 9, 30, 12))
        #expect(result.map(\.value) == [21])
    }

    @Test func partialBucketIsPlottedNoLaterThanNow() {
        let now = date(2026, 9, 3, 12)
        let result = points([run(date(2026, 8, 5), km: 10), run(date(2026, 9, 2), km: 5)],
                            interval: .month, from: date(2026, 8, 1), now: now)
        #expect(result.map(\.isPartial) == [false, true])
        #expect(result[0].x == date(2026, 8, 16, 12))   // midpoint of August
        #expect(result[1].x == now)
    }

    @Test func summaryTotalsTheRangeAndAveragesItPerWeek() {
        let workouts = [run(date(2026, 9, 1), km: 30), run(date(2026, 9, 10), km: 40),
                        run(date(2026, 9, 20), km: 100)]
        let from = date(2026, 9, 1), to = date(2026, 9, 15)
        let total = HistorySeries.summary(workouts: workouts, heartRates: [:], metric: .distance,
                                          activity: .run, from: from, to: to)
        #expect(total == 70)
        #expect(HistoryMetric.distance.perWeek(70, days: 14) == 35)
    }

    @Test func longerWindowsDefaultToCoarserIntervals() {
        #expect(HistoryWindow.allCases.map(\.defaultInterval)
                == [.week, .week, .twoWeeks, .month, .month, .month])
    }

    @Test func windowsLongerThanTheDataShowAllOfIt() {
        let domain: TimeInterval = 200 * 86_400
        #expect(HistoryWindow.year1.length(domain: domain) == domain)
        #expect(HistoryWindow.all.length(domain: domain) == domain)
        #expect(HistoryWindow.weeks16.length(domain: domain) == 16 * 7 * 86_400)
    }

    // MARK: Year totals

    private func yearTotals(_ workouts: [WorkoutSummary], now: Date) -> YearTotals {
        YearTotals(workouts: workouts, activity: .run, now: now, calendar: Self.calendar)
    }

    @Test func yearTotalsStopLastYearAfterTheSameDate() {
        let result = yearTotals([
            run(date(2024, 12, 31), km: 100),
            run(date(2025, 1, 1), km: 5, minutes: 30),
            // The whole day counts, also when it is still morning now.
            run(date(2025, 12, 22, 12), km: 7, minutes: 40),
            run(date(2025, 12, 23), km: 200),
            run(date(2026, 1, 1), km: 10, minutes: 60),
            run(date(2026, 12, 22), km: 11, minutes: 60)
        ], now: date(2026, 12, 22, 9))
        #expect(result.thisYear.distanceKm == 21)
        #expect(result.thisYear.duration == 7200)
        #expect(result.thisYear.count == 2)
        #expect(result.lastYear?.distanceKm == 12)
        #expect(result.lastYear?.duration == 4200)
        #expect(result.lastYear?.count == 2)
        #expect(result.lastYearDataStart == nil)
    }

    @Test func leapDayComparesWithTheEndOfFebruary() {
        let result = yearTotals([run(date(2026, 6, 1), km: 1), run(date(2027, 2, 28), km: 5),
                                 run(date(2027, 3, 1), km: 50), run(date(2028, 2, 29), km: 8)],
                                now: date(2028, 2, 29, 12))
        #expect(result.thisYear.distanceKm == 8)
        #expect(result.lastYear?.distanceKm == 5)
    }

    @Test func yearAfterALeapYearComparesByDateNotByDayCount() {
        let workouts = [run(date(2027, 6, 1), km: 1), run(date(2028, 2, 28), km: 5),
                        run(date(2028, 2, 29), km: 8), run(date(2028, 3, 1), km: 3)]
        #expect(yearTotals(workouts, now: date(2029, 2, 28, 12)).lastYear?.distanceKm == 5)
        #expect(yearTotals(workouts, now: date(2029, 3, 1, 12)).lastYear?.distanceKm == 16)
    }

    @Test func dataStartingLastYearIsMarkedAsIncomplete() {
        let first = run(date(2025, 3, 4), km: 5)
        let result = yearTotals([run(date(2026, 1, 5), km: 9), first], now: date(2026, 12, 22, 9))
        #expect(result.lastYear?.distanceKm == 5)
        #expect(result.lastYearDataStart == first.start)
    }

    @Test func nothingIsComparedBeforeTheDataStarts() {
        // The first run came later last year than today's date.
        let result = yearTotals([run(date(2025, 11, 1), km: 5), run(date(2026, 2, 1), km: 9)],
                                now: date(2026, 2, 10, 9))
        #expect(result.thisYear.distanceKm == 9)
        #expect(result.lastYear == nil)
        #expect(result.lastYearDataStart == nil)
        #expect(yearTotals([], now: date(2026, 2, 10)).lastYear == nil)
    }

    @Test func aBreakLastYearIsZeroRatherThanMissing() {
        let result = yearTotals([run(date(2024, 5, 1), km: 5), run(date(2026, 2, 1), km: 9)],
                                now: date(2026, 2, 10, 9))
        #expect(result.lastYear?.distanceKm == 0)
        #expect(result.lastYearDataStart == nil)
    }
}
