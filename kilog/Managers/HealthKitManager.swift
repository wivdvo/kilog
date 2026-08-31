//
//  HealthKitManager.swift
//  kilog
//
//  Created by Willem van der Vorst on 08.04.26.
//

import Foundation
import HealthKit
import Observation

// MARK: - HealthKit Manager

@MainActor
@Observable
class HealthKitManager {
    @ObservationIgnored private let healthStore = HKHealthStore()
    var weeklyMileage: [WeeklyMileage] = []
    var dailyMileage: [DailyMileage] = []
    // Days (keyed by start-of-day) where hiking made up the majority of the
    // day's distance. Used to auto-classify those days as hikes unless the user
    // has set an explicit type.
    var autoHikeDates: Set<Date> = []
    var isAuthorized = false
    var authorizationError: Error?
    @ObservationIgnored var includeHiking: Bool = true

    // Tracks the in-flight fetch so overlapping refreshes (scene activation,
    // toggling hiking, etc.) coalesce and stale results can't clobber newer ones.
    @ObservationIgnored private var fetchTask: Task<Void, Never>?

    // Number of weeks of history to display.
    private static let numberOfWeeks = 16

    // MARK: Authorization

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            return
        }

        let distanceType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)!
        let workoutType = HKObjectType.workoutType()

        do {
            try await healthStore.requestAuthorization(toShare: [], read: [distanceType, workoutType])
            isAuthorized = true
            await fetchMileage()
        } catch {
            authorizationError = error
        }
    }

    // MARK: Data Fetching

    func refreshData() async {
        await fetchMileage()
    }

    /// Fetches all running (and optionally hiking) workouts for the trailing
    /// 16-week window in a single query, then buckets them into daily and
    /// weekly totals locally. This replaces the previous approach of issuing
    /// one query per day (~128 queries per refresh).
    ///
    /// Cancels any in-flight fetch first so that overlapping refreshes complete
    /// in order and an older, slower query can't overwrite fresher data.
    func fetchMileage() async {
        fetchTask?.cancel()
        let task = Task { await self.performFetch() }
        fetchTask = task
        await task.value
    }

    private func performFetch() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        var calendar = Calendar.current
        calendar.firstWeekday = 2 // Monday = 2

        let now = Date()
        let numberOfWeeks = Self.numberOfWeeks

        // Monday of the current week, and the Monday that begins the window.
        guard let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
              let windowStart = calendar.date(byAdding: .weekOfYear, value: -(numberOfWeeks - 1), to: currentWeekStart) else {
            return
        }

        // Fetch every relevant workout in the window once.
        let workouts = await fetchWorkouts(from: windowStart, to: now)

        // A newer fetch superseded this one while the query was running.
        if Task.isCancelled { return }

        // Sum distances into per-day buckets keyed by the workout's start day,
        // tracking hiking distance separately so we can flag days that were
        // mostly hiking.
        var metersByDay: [Date: Double] = [:]
        var hikingMetersByDay: [Date: Double] = [:]
        for workout in workouts {
            let day = calendar.startOfDay(for: workout.startDate)
            let meters = workout.totalDistance?.doubleValue(for: .meter()) ?? 0
            metersByDay[day, default: 0] += meters
            if workout.workoutActivityType == .hiking {
                hikingMetersByDay[day, default: 0] += meters
            }
        }

        // A day counts as an auto-hike when hiking is more than half its distance.
        var hikeDates: Set<Date> = []
        for (day, total) in metersByDay where total > 0 {
            if (hikingMetersByDay[day] ?? 0) > total / 2 {
                hikeDates.insert(day)
            }
        }

        var weeks: [WeeklyMileage] = []
        var days: [DailyMileage] = []

        for weekOffset in 0..<numberOfWeeks {
            guard let mondayOfWeek = calendar.date(byAdding: .weekOfYear, value: -weekOffset, to: currentWeekStart),
                  let endOfWeek = calendar.date(byAdding: .day, value: 7, to: mondayOfWeek) else {
                continue
            }

            var weekMeters = 0.0
            for dayOfWeek in 0..<7 {
                guard let targetDate = calendar.date(byAdding: .day, value: dayOfWeek, to: mondayOfWeek) else {
                    continue
                }
                let startOfDay = calendar.startOfDay(for: targetDate)
                let dayMeters = metersByDay[startOfDay] ?? 0
                weekMeters += dayMeters

                days.append(DailyMileage(
                    date: startOfDay,
                    distanceInKm: dayMeters / 1000.0,
                    weekOffset: weekOffset,
                    dayOfWeek: dayOfWeek
                ))
            }

            weeks.insert(WeeklyMileage(
                weekStartDate: mondayOfWeek,
                weekEndDate: endOfWeek,
                distanceInKm: weekMeters / 1000.0
            ), at: 0) // Insert at beginning to maintain chronological order
        }

        weeklyMileage = weeks
        dailyMileage = days.sorted { $0.date < $1.date }
        autoHikeDates = hikeDates
    }

    // MARK: Private Helpers

    /// Fetches all running (and optionally hiking) workouts overlapping the given range.
    private func fetchWorkouts(from startDate: Date, to endDate: Date) async -> [HKWorkout] {
        // Predicate for running workouts (includes outdoor, treadmill, and trail)
        let runningPredicate = HKQuery.predicateForWorkouts(with: .running)

        // Optionally include hiking workouts
        let workoutTypePredicate: NSPredicate
        if includeHiking {
            let hikingPredicate = HKQuery.predicateForWorkouts(with: .hiking)
            workoutTypePredicate = NSCompoundPredicate(orPredicateWithSubpredicates: [runningPredicate, hikingPredicate])
        } else {
            workoutTypePredicate = runningPredicate
        }

        // Date range predicate - no options means workouts that overlap with the range
        let datePredicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])
        let compound = NSCompoundPredicate(andPredicateWithSubpredicates: [workoutTypePredicate, datePredicate])

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: compound,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                guard let workouts = samples as? [HKWorkout], error == nil else {
                    continuation.resume(returning: [])
                    return
                }
                continuation.resume(returning: workouts)
            }

            self.healthStore.execute(query)
        }
    }
}

// MARK: - Weekly Mileage Model

// DateFormatter creation is expensive, so cache the ones used in list/chart
// rendering rather than allocating a new formatter on every property access.
private let weekLabelFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MMM d"
    return f
}()

private let weekRangeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "d MMM"
    return f
}()

struct WeeklyMileage: Identifiable {
    // Stable identity keyed on the week's Monday. Using the date (rather than a
    // fresh UUID per fetch) lets SwiftUI recognize the same weeks across
    // refreshes, so the chart doesn't replay its entrance animation from zero
    // every time the app returns to the foreground.
    var id: Date { weekStartDate }
    let weekStartDate: Date
    let weekEndDate: Date
    let distanceInKm: Double

    // Format for display (e.g., "Mar 15")
    var weekLabel: String {
        weekLabelFormatter.string(from: weekStartDate)
    }

    // Week range format (e.g., "Week 15 Mar to 21 Mar")
    var weekRangeLabel: String {
        let startStr = weekRangeFormatter.string(from: weekStartDate)

        // Calculate the actual end date (Sunday)
        guard let actualEndDate = Calendar.current.date(byAdding: .day, value: -1, to: weekEndDate) else {
            return "Week \(startStr) to \(weekRangeFormatter.string(from: weekEndDate))"
        }

        let endStr = weekRangeFormatter.string(from: actualEndDate)
        return "Week \(startStr) to \(endStr)"
    }

    // Week number for reference
    var weekNumber: Int {
        Calendar.current.component(.weekOfYear, from: weekStartDate)
    }
}

// MARK: - Daily Mileage Model

private let dailyDateLabelFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEE, MMM d"
    return f
}()

struct DailyMileage: Identifiable {
    // Stable identity keyed on the day itself (see WeeklyMileage.id) so refreshes
    // reuse existing views instead of re-inserting them and re-animating.
    var id: Date { date }
    let date: Date
    let distanceInKm: Double
    let weekOffset: Int // 0 = current week, 1 = last week, etc.
    let dayOfWeek: Int  // 0 = Monday, 6 = Sunday

    // Format for display (e.g., "Mon, Mar 15")
    var dateLabel: String {
        dailyDateLabelFormatter.string(from: date)
    }
}
