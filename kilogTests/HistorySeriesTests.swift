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

    private func points(_ workouts: [WorkoutSummary], interval: HistoryInterval,
                        from: Date, now: Date) -> [HistoryPoint] {
        HistorySeries.points(workouts: workouts, interval: interval, from: from, to: now, calendar: Self.calendar)
    }

    @Test func weekBucketsStartOnMondayAndSumDistance() {
        let result = points([run(date(2026, 9, 21), km: 10), run(date(2026, 9, 27), km: 5),
                             run(date(2026, 9, 28), km: 8)],
                            interval: .week, from: date(2026, 9, 21), now: date(2026, 9, 30, 12))
        #expect(result.map(\.start) == [date(2026, 9, 21), date(2026, 9, 28)])
        #expect(result.map(\.distanceKm) == [15, 8])
        #expect(result.map(\.isPartial) == [false, true])
    }

    @Test func monthsPlotTotalsAndWeeklyRatesUseTheirLength() {
        let result = points([run(date(2026, 2, 10), km: 40), run(date(2026, 3, 10), km: 31)],
                            interval: .month, from: date(2026, 2, 1), now: date(2026, 4, 15))
        #expect(result.map(\.distanceKm) == [40, 31, 0])
        // February: 40 km over 4 weeks. March: 31 km over 31/7 weeks.
        #expect(result[0].perWeek == 10)
        #expect(abs(result[1].perWeek - 7) < 1e-9)
    }

    @Test func partialBucketCountsDaysThroughToday() {
        let result = points([run(date(2026, 9, 2), km: 21)], interval: .month,
                            from: date(2026, 9, 1), now: date(2026, 9, 3, 12))
        // 21 km over Sep 1–3 is a 49 km/wk rate, not 21 km spread over all of September.
        #expect(result[0].days == 3)
        #expect(result[0].perWeek == 49)
    }

    @Test func twoWeekBucketsKeepFixedPairsWhateverTheRangeStart() {
        let workouts = [run(date(2026, 9, 8), km: 3), run(date(2026, 9, 15), km: 4),
                        run(date(2026, 9, 22), km: 5)]
        let now = date(2026, 9, 30, 12)
        let fromPairStart = points(workouts, interval: .twoWeeks, from: date(2026, 9, 7), now: now)
        let fromMidPair = points(workouts, interval: .twoWeeks, from: date(2026, 9, 14), now: now)
        // Pairs anchored at Monday 2001-01-01: Sep 7–20 and Sep 21–Oct 4.
        #expect(fromPairStart.map(\.start) == [date(2026, 9, 7), date(2026, 9, 21)])
        #expect(fromPairStart.map(\.distanceKm) == [7, 5])
        #expect(fromMidPair.map(\.start) == fromPairStart.map(\.start))
    }

    @Test func hikesCountAndWeeksWithoutWorkoutsAreZero() {
        let workouts = [run(date(2026, 9, 7), km: 10), run(date(2026, 9, 8), km: 5, type: .hiking),
                        run(date(2026, 9, 21), km: 10)]
        let result = points(workouts, interval: .week, from: date(2026, 9, 7), now: date(2026, 9, 27, 12))
        #expect(result.map(\.distanceKm) == [15, 0, 10])
    }

    @Test func partialBucketIsPlottedNoLaterThanNow() {
        let now = date(2026, 9, 3, 12)
        let result = points([run(date(2026, 8, 5), km: 10), run(date(2026, 9, 2), km: 5)],
                            interval: .month, from: date(2026, 8, 1), now: now)
        #expect(result.map(\.isPartial) == [false, true])
        #expect(result[0].x == date(2026, 8, 16, 12))   // midpoint of August
        #expect(result[1].x == now)
    }

    @Test func theVisibleRangeIsTotaledAndAveragedPerWeek() {
        let workouts = [run(date(2026, 9, 1), km: 30), run(date(2026, 9, 10), km: 40),
                        run(date(2026, 9, 20), km: 100)]
        let from = date(2026, 9, 1), to = date(2026, 9, 15)
        #expect(HistorySeries.distance(of: workouts, from: from, to: to) == 70)
        #expect(HistorySeries.perWeek(70, days: 14) == 35)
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
        YearTotals(workouts: workouts, now: now, calendar: Self.calendar)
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
