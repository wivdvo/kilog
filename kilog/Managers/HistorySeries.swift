//
//  HistorySeries.swift
//  kilog
//

import Foundation
import HealthKit

// MARK: - Workout Summary

/// The per-workout facts the History charts need. Summaries are small and
/// immutable, so the History tab never keeps (or re-fetches) HealthKit objects.
struct WorkoutSummary: Identifiable, Equatable {
    let id: UUID
    let start: Date
    // Wall-clock end; `duration` excludes pauses, so it can be shorter.
    let end: Date
    let type: HKWorkoutActivityType
    let distanceKm: Double
    let duration: TimeInterval
    // The app that wrote the workout. Average heart rate prefers samples from
    // the same source so readings from other devices don't mix in.
    let source: HKSource?

    init(id: UUID = UUID(), start: Date, end: Date? = nil, type: HKWorkoutActivityType,
         distanceKm: Double, duration: TimeInterval, source: HKSource? = nil) {
        self.id = id
        self.start = start
        self.end = end ?? start.addingTimeInterval(duration)
        self.type = type
        self.distanceKm = distanceKm
        self.duration = duration
        self.source = source
    }

    init(_ workout: HKWorkout) {
        self.init(
            id: workout.uuid,
            start: workout.startDate,
            end: workout.endDate,
            type: workout.workoutActivityType,
            distanceKm: (workout.totalDistance?.doubleValue(for: .meter()) ?? 0) / 1000,
            duration: workout.duration,
            source: workout.sourceRevision.source
        )
    }
}

extension ActivityMode {
    /// The workout type that pace, speed and heart rate are measured on. Hikes
    /// and walks still count toward running distance, but not toward pace.
    var coreWorkoutType: HKWorkoutActivityType {
        self == .bike ? .cycling : .running
    }
}

// MARK: - Tally

/// Totals for a span of days. Every metric is derived from a tally, so weekly,
/// two-week and monthly buckets all share one aggregation path.
struct Tally: Equatable {
    var distanceKm = 0.0
    var duration: TimeInterval = 0
    var count = 0
    var longestKm = 0.0
    // Core workouts only (see `ActivityMode.coreWorkoutType`).
    var paceDistanceKm = 0.0
    var paceDuration: TimeInterval = 0
    // Heart rate weighted by workout duration: Σ(avg bpm × seconds).
    var heartBeats = 0.0
    var heartRateDuration: TimeInterval = 0

    mutating func add(_ workout: WorkoutSummary, activity: ActivityMode, heartRate: Double?) {
        distanceKm += workout.distanceKm
        duration += workout.duration
        count += 1
        longestKm = max(longestKm, workout.distanceKm)
        guard workout.type == activity.coreWorkoutType else { return }
        paceDistanceKm += workout.distanceKm
        paceDuration += workout.duration
        if let heartRate {
            heartBeats += heartRate * workout.duration
            heartRateDuration += workout.duration
        }
    }

    static func + (lhs: Tally, rhs: Tally) -> Tally {
        Tally(
            distanceKm: lhs.distanceKm + rhs.distanceKm,
            duration: lhs.duration + rhs.duration,
            count: lhs.count + rhs.count,
            longestKm: max(lhs.longestKm, rhs.longestKm),
            paceDistanceKm: lhs.paceDistanceKm + rhs.paceDistanceKm,
            paceDuration: lhs.paceDuration + rhs.paceDuration,
            heartBeats: lhs.heartBeats + rhs.heartBeats,
            heartRateDuration: lhs.heartRateDuration + rhs.heartRateDuration
        )
    }
}

// MARK: - Options

enum HistoryMetric: String, CaseIterable, Codable, Identifiable {
    case distance, time, count, pace, longest, heartRate

    var id: Self { self }

    func title(for activity: ActivityMode) -> String {
        switch self {
        case .distance: "Distance"
        case .time: "Time"
        case .count: activity == .bike ? "Rides" : "Runs"
        case .pace: activity == .bike ? "Avg Speed" : "Avg Pace"
        case .longest: activity == .bike ? "Longest Ride" : "Longest Run"
        case .heartRate: "Avg Heart Rate"
        }
    }

    /// Sums grow with bucket length, so only they can be shown per week.
    var isAdditive: Bool {
        self == .distance || self == .time || self == .count
    }

    /// Faster paces are smaller numbers; flip the axis so faster reads as up.
    func isInverted(for activity: ActivityMode) -> Bool {
        self == .pace && activity == .run
    }

    /// The metric's value for a tally, or nil when there is nothing to average
    /// (averages leave a gap instead of dropping to 0).
    func value(_ tally: Tally, activity: ActivityMode) -> Double? {
        switch self {
        case .distance:
            return tally.distanceKm
        case .time:
            return tally.duration / 3600
        case .count:
            return Double(tally.count)
        case .pace:
            guard tally.paceDistanceKm > 0, tally.paceDuration > 0 else { return nil }
            return activity == .bike
                ? tally.paceDistanceKm / (tally.paceDuration / 3600)
                : tally.paceDuration / tally.paceDistanceKm
        case .longest:
            guard tally.count > 0 else { return nil }
            return tally.longestKm
        case .heartRate:
            guard tally.heartRateDuration > 0 else { return nil }
            return tally.heartBeats / tally.heartRateDuration
        }
    }

    /// A sum spread over `days` as a weekly rate. Nil for averages, which
    /// don't grow with the length of the span.
    func perWeek(_ value: Double, days: Double) -> Double? {
        guard isAdditive, days > 0 else { return nil }
        return value * 7 / days
    }

    /// Full value label, e.g. "42.3 km", "4.5 runs/wk", "5:26 /km", "152 bpm".
    func format(_ value: Double, activity: ActivityMode, perWeek: Bool = false) -> String {
        let suffix = isAdditive && perWeek ? "/wk" : ""
        switch self {
        case .distance, .longest: return String(format: "%.1f km", value) + suffix
        case .time: return String(format: "%.1f h", value) + suffix
        case .count:
            return (perWeek ? String(format: "%.1f", value) : String(Int(value.rounded())))
                + (activity == .bike ? " rides" : " runs") + suffix
        case .pace:
            return activity == .bike ? String(format: "%.1f km/h", value) : Self.minutesSeconds(value) + " /km"
        case .heartRate: return "\(Int(value.rounded())) bpm"
        }
    }

    /// Compact y-axis label. Ticks can fall between whole numbers when the
    /// range is narrow, so those keep one decimal instead of repeating.
    func axisLabel(_ value: Double, activity: ActivityMode) -> String {
        let number = value.rounded() == value ? "\(Int(value))" : String(format: "%.1f", value)
        switch self {
        case .distance, .longest: return number + " km"
        case .time: return number + " h"
        case .count, .heartRate: return number
        case .pace: return activity == .bike ? number : Self.minutesSeconds(value)
        }
    }

    private static func minutesSeconds(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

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
    let value: Double
    // The bucket is still in progress (it ends after now).
    let isPartial: Bool
    // Whole days covered so far, including today while in progress, so the
    // weekly rate of an unfinished month isn't diluted by days still to come.
    let days: Double
    // Points in one segment are consecutive buckets; a bucket without a value
    // (e.g. no runs to average) starts a new one, so lines don't bridge gaps.
    let segment: Int
}

enum HistorySeries {
    /// Buckets `workouts` from the bucket containing `from` up to `now`.
    /// Buckets without a value (averages over no workouts) are left out.
    static func points(
        workouts: [WorkoutSummary],
        heartRates: [UUID: Double],
        metric: HistoryMetric,
        activity: ActivityMode,
        interval: HistoryInterval,
        from: Date,
        to now: Date,
        calendar: Calendar
    ) -> [HistoryPoint] {
        var daily: [Date: Tally] = [:]
        for workout in workouts {
            daily[calendar.startOfDay(for: workout.start), default: Tally()]
                .add(workout, activity: activity, heartRate: heartRates[workout.id])
        }

        func tally(from start: Date, to end: Date) -> Tally {
            var total = Tally()
            var day = start
            while day < end {
                if let tally = daily[day] { total = total + tally }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
            return total
        }

        let today = calendar.startOfDay(for: now)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: today) ?? now

        var result: [HistoryPoint] = []
        var segment = 0
        var skipped = false
        var start = interval.bucketStart(for: from, calendar: calendar)
        while start < now {
            let end = interval.bucketEnd(forStart: start, calendar: calendar)
            if let value = metric.value(tally(from: start, to: end), activity: activity) {
                if skipped, !result.isEmpty { segment += 1 }
                skipped = false
                let midpoint = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
                let days = calendar.dateComponents([.day], from: start, to: min(end, endOfToday)).day ?? 7
                result.append(HistoryPoint(start: start, end: end, x: min(midpoint, now),
                                           value: value, isPartial: end > now, days: Double(days),
                                           segment: segment))
            } else {
                skipped = true
            }
            start = end
        }
        return result
    }

    /// The metric over a whole date range, e.g. the visible part of a chart.
    static func summary(
        workouts: [WorkoutSummary],
        heartRates: [UUID: Double],
        metric: HistoryMetric,
        activity: ActivityMode,
        from: Date,
        to: Date
    ) -> Double? {
        var tally = Tally()
        for workout in workouts where workout.start >= from && workout.start < to {
            tally.add(workout, activity: activity, heartRate: heartRates[workout.id])
        }
        return metric.value(tally, activity: activity)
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

    init(workouts: [WorkoutSummary], activity: ActivityMode, now: Date, calendar: Calendar) {
        func total(from start: Date, to end: Date) -> Tally {
            var tally = Tally()
            for workout in workouts where workout.start >= start && workout.start < end {
                tally.add(workout, activity: activity, heartRate: nil)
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
