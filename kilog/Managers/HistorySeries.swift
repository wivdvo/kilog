//
//  HistorySeries.swift
//  kilog
//

import Foundation
import HealthKit

// MARK: - Workout Summary

/// The per-workout facts the app needs. Summaries are small and immutable, so
/// no tab keeps (or re-fetches) HealthKit objects.
struct WorkoutSummary: Identifiable, Equatable {
    let id: UUID
    let start: Date
    let type: HKWorkoutActivityType
    let distanceKm: Double
    // Without pauses.
    let duration: TimeInterval

    init(id: UUID = UUID(), start: Date, type: HKWorkoutActivityType,
         distanceKm: Double, duration: TimeInterval) {
        self.id = id
        self.start = start
        self.type = type
        self.distanceKm = distanceKm
        self.duration = duration
    }

    init(_ workout: HKWorkout) {
        self.init(
            id: workout.uuid,
            start: workout.startDate,
            type: workout.workoutActivityType,
            distanceKm: (workout.totalDistance?.doubleValue(for: .meter()) ?? 0) / 1000,
            duration: workout.duration
        )
    }
}

// MARK: - Tally

/// Totals for a span of time.
struct Tally: Equatable {
    var distanceKm = 0.0
    var duration: TimeInterval = 0
    var count = 0

    mutating func add(_ workout: WorkoutSummary) {
        distanceKm += workout.distanceKm
        duration += workout.duration
        count += 1
    }
}

// MARK: - Options

enum HistoryInterval: String, CaseIterable, Identifiable {
    case week, twoWeeks, month

    var id: Self { self }

    var label: String {
        switch self {
        case .week: "Week"
        case .twoWeeks: "2W"
        case .month: "Month"
        }
    }

    /// Start of the bucket containing `date`. Weeks follow the calendar's first
    /// weekday (Monday in this app). Two-week buckets pair weeks counted from
    /// Monday 2001-01-01, so the pairing never shifts as time moves on.
    func bucketStart(for date: Date, calendar: Calendar) -> Date {
        switch self {
        case .week:
            return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        case .twoWeeks:
            let week = HistoryInterval.week.bucketStart(for: date, calendar: calendar)
            guard let anchor = calendar.date(from: DateComponents(year: 2001, month: 1, day: 1)),
                  let days = calendar.dateComponents([.day], from: anchor, to: week).day else { return week }
            let weeks = Int((Double(days) / 7).rounded(.down))
            let offset = ((weeks % 2) + 2) % 2
            return calendar.date(byAdding: .day, value: -7 * offset, to: week) ?? week
        case .month:
            return calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        }
    }

    func bucketEnd(forStart start: Date, calendar: Calendar) -> Date {
        let end: Date?
        switch self {
        case .week: end = calendar.date(byAdding: .day, value: 7, to: start)
        case .twoWeeks: end = calendar.date(byAdding: .day, value: 14, to: start)
        case .month: end = calendar.date(byAdding: .month, value: 1, to: start)
        }
        return end ?? start.addingTimeInterval(86_400)
    }
}

enum HistoryWindow: String, CaseIterable, Identifiable {
    case weeks16, months6, year1, years2, years5, all

    var id: Self { self }

    var label: String {
        switch self {
        case .weeks16: "16W"
        case .months6: "6M"
        case .year1: "1Y"
        case .years2: "2Y"
        case .years5: "5Y"
        case .all: "All"
        }
    }

    /// The interval the window opens with, so the point count stays readable.
    var defaultInterval: HistoryInterval {
        switch self {
        case .weeks16, .months6: .week
        case .year1: .twoWeeks
        case .years2, .years5, .all: .month
        }
    }

    private var days: Double? {
        switch self {
        case .weeks16: 16 * 7
        case .months6: 183
        case .year1: 365
        case .years2: 730
        case .years5: 1826
        case .all: nil
        }
    }

    /// Visible time span. A window longer than the data shows all of it.
    func length(domain: TimeInterval) -> TimeInterval {
        guard let days else { return domain }
        return min(days * 86_400, domain)
    }
}

// MARK: - Points

struct HistoryPoint: Identifiable, Equatable {
    var id: Date { start }
    let start: Date
    let end: Date
    // Where the point is drawn: the bucket's midpoint, but never past now.
    let x: Date
    let distanceKm: Double
    // The bucket is still in progress (it ends after now).
    let isPartial: Bool
    // Whole days covered so far, including today while in progress, so the
    // weekly rate of an unfinished month isn't diluted by days still to come.
    let days: Double

    /// The distance as a weekly rate.
    var perWeek: Double { HistorySeries.perWeek(distanceKm, days: days) }
}

enum HistorySeries {
    /// The distance per bucket, from the bucket containing `from` up to `now`.
    /// Buckets without workouts are 0.
    static func points(
        workouts: [WorkoutSummary],
        interval: HistoryInterval,
        from: Date,
        to now: Date,
        calendar: Calendar
    ) -> [HistoryPoint] {
        var distances: [Date: Double] = [:]
        for workout in workouts {
            distances[interval.bucketStart(for: workout.start, calendar: calendar), default: 0] += workout.distanceKm
        }

        let today = calendar.startOfDay(for: now)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: today) ?? now

        var result: [HistoryPoint] = []
        var start = interval.bucketStart(for: from, calendar: calendar)
        while start < now {
            let end = interval.bucketEnd(forStart: start, calendar: calendar)
            let midpoint = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
            let days = calendar.dateComponents([.day], from: start, to: min(end, endOfToday)).day ?? 7
            result.append(HistoryPoint(start: start, end: end, x: min(midpoint, now),
                                       distanceKm: distances[start] ?? 0, isPartial: end > now, days: Double(days)))
            start = end
        }
        return result
    }

    /// The distance over a whole date range, e.g. the visible part of the chart.
    static func distance(of workouts: [WorkoutSummary], from: Date, to: Date) -> Double {
        workouts.reduce(0) { $1.start >= from && $1.start < to ? $0 + $1.distanceKm : $0 }
    }

    /// A sum spread over `days` as a weekly rate.
    static func perWeek(_ value: Double, days: Double) -> Double {
        value * 7 / days
    }
}

// MARK: - Year Totals

/// This calendar year so far, next to last year up to and including the same date.
struct YearTotals: Equatable {
    let thisYear: Tally
    // Nil when the data only starts after this date last year: there is
    // nothing to compare with, which is not the same as 0 km.
    let lastYear: Tally?
    // Set when the data starts during the compared part of last year, so
    // last year's totals may be too low.
    let lastYearDataStart: Date?

    init(workouts: [WorkoutSummary], now: Date, calendar: Calendar) {
        func total(from start: Date, to end: Date) -> Tally {
            var tally = Tally()
            for workout in workouts where workout.start >= start && workout.start < end {
                tally.add(workout)
            }
            return tally
        }

        let today = calendar.startOfDay(for: now)
        // On 29 February this is 28 February, so all of last February counts.
        guard let sameDay = calendar.date(byAdding: .year, value: -1, to: today),
              let yearStart = calendar.dateInterval(of: .year, for: today)?.start,
              let lastYearStart = calendar.dateInterval(of: .year, for: sameDay)?.start,
              let end = calendar.date(byAdding: .day, value: 1, to: today),
              let lastYearEnd = calendar.date(byAdding: .day, value: 1, to: sameDay) else {
            thisYear = Tally()
            lastYear = nil
            lastYearDataStart = nil
            return
        }

        thisYear = total(from: yearStart, to: end)
        if let first = workouts.map(\.start).min(), first < lastYearEnd {
            lastYear = total(from: lastYearStart, to: lastYearEnd)
            lastYearDataStart = first >= lastYearStart ? first : nil
        } else {
            lastYear = nil
            lastYearDataStart = nil
        }
    }
}
