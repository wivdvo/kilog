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
final class HealthKitManager {
    @ObservationIgnored private let healthStore = HKHealthStore()
    var weeklyMileage: [WeeklyMileage] = []
    var dailyMileage: [DailyMileage] = []
    // Cycling equivalents of the running totals above.
    var cyclingWeeklyMileage: [WeeklyMileage] = []
    var cyclingDailyMileage: [DailyMileage] = []
    // Days (keyed by start-of-day) where hiking made up the majority of the
    // day's distance. Used to auto-classify those days as hikes unless the user
    // has set an explicit type.
    var autoHikeDates: Set<Date> = []
    // Days that were mostly walking, auto-classified as walks (purple squircle).
    var autoWalkDates: Set<Date> = []
    // Cycling equivalent: days that were mostly indoor cycling, auto-classified
    // with the same orange circle used for hikes on the running page.
    var autoIndoorCycleDates: Set<Date> = []
    var isAuthorized = false
    var authorizationError: Error?
    // True while a data fetch is in flight.
    var isLoading = false
    // Flips true once the first fetch completes. Until then the UI shows a
    // loading indicator instead of the empty/zeroed charts.
    var hasLoadedOnce = false
    @ObservationIgnored var includeRunning: Bool = true
    @ObservationIgnored var includeCycling: Bool = true
    @ObservationIgnored var includeHiking: Bool = true
    @ObservationIgnored var includeWalking: Bool = false

    /// The weekly totals for the given activity.
    func weeklyMileage(for activity: ActivityMode) -> [WeeklyMileage] {
        activity == .bike ? cyclingWeeklyMileage : weeklyMileage
    }

    /// The daily totals for the given activity.
    func dailyMileage(for activity: ActivityMode) -> [DailyMileage] {
        activity == .bike ? cyclingDailyMileage : dailyMileage
    }

    // Tracks the in-flight fetch so overlapping refreshes (scene activation,
    // toggling hiking, etc.) coalesce and stale results can't clobber newer ones.
    @ObservationIgnored private let refreshCoordinator = RefreshCoordinator<FetchConfiguration>()

    private struct FetchConfiguration: Equatable {
        let includeRunning: Bool
        let includeCycling: Bool
        let includeHiking: Bool
        let includeWalking: Bool
        let calendar: Calendar
        let day: Date
    }

    // Number of weeks of history to display.
    private static let numberOfWeeks = 16

    // MARK: Authorization

    @discardableResult
    func requestAuthorization() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else {
            return false
        }

        let distanceType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)!
        let cyclingDistanceType = HKQuantityType.quantityType(forIdentifier: .distanceCycling)!
        let workoutType = HKObjectType.workoutType()

        do {
            try await healthStore.requestAuthorization(toShare: [], read: [distanceType, cyclingDistanceType, workoutType])
            isAuthorized = true
            return await fetchMileage()
        } catch {
            authorizationError = error
            return false
        }
    }

    // MARK: Data Fetching

    @discardableResult
    func refreshData() async -> Bool {
        await fetchMileage()
    }

    /// Share equivalent refreshes; replace an in-flight request when its
    /// settings or calendar day changes. Only the accepted request assesses goals.
    @discardableResult
    func fetchMileage() async -> Bool {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let configuration = FetchConfiguration(
            includeRunning: includeRunning,
            includeCycling: includeCycling,
            includeHiking: includeHiking,
            includeWalking: includeWalking,
            calendar: calendar,
            day: calendar.startOfDay(for: Date())
        )
        return await refreshCoordinator.run(configuration: configuration) {
            self.isLoading = true
            await self.performFetch(configuration: configuration)
            guard !Task.isCancelled else { return }
            self.isLoading = false
            self.hasLoadedOnce = true
        }
    }

    private func performFetch(configuration: FetchConfiguration) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        let calendar = configuration.calendar

        let now = Date()
        let numberOfWeeks = Self.numberOfWeeks

        // Monday of the current week, and the Monday that begins the window.
        guard let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
              let windowStart = calendar.date(byAdding: .weekOfYear, value: -(numberOfWeeks - 1), to: currentWeekStart) else {
            return
        }

        // Snapshot the settings for this refresh. Running and cycling are
        // independent HealthKit reads, so start both before awaiting either.
        // This avoids paying their query latency serially.
        let shouldFetchRunning = configuration.includeRunning
        let shouldFetchCycling = configuration.includeCycling
        let runningPredicate = runningActivityPredicate(
            includeHiking: configuration.includeHiking,
            includeWalking: configuration.includeWalking
        )
        let cyclingPredicate = HKQuery.predicateForWorkouts(with: .cycling)

        async let runningWorkouts = fetchWorkouts(
            activityPredicate: runningPredicate,
            from: windowStart,
            to: now,
            enabled: shouldFetchRunning
        )
        async let cyclingWorkouts = fetchWorkouts(
            activityPredicate: cyclingPredicate,
            from: windowStart,
            to: now,
            enabled: shouldFetchCycling
        )

        let (fetchedRunningWorkouts, fetchedCyclingWorkouts) = await (runningWorkouts, cyclingWorkouts)
        if Task.isCancelled { return }

        // MARK: Running (+ hiking)

        if shouldFetchRunning {
            // Sum distances into per-day buckets keyed by the workout's start day,
            // tracking hiking and walking distance separately so we can flag days
            // that were mostly one or the other.
            var metersByDay: [Date: Double] = [:]
            var hikingMetersByDay: [Date: Double] = [:]
            var walkingMetersByDay: [Date: Double] = [:]
            for workout in fetchedRunningWorkouts {
                let day = calendar.startOfDay(for: workout.startDate)
                let meters = workout.totalDistance?.doubleValue(for: .meter()) ?? 0
                metersByDay[day, default: 0] += meters
                if workout.workoutActivityType == .hiking {
                    hikingMetersByDay[day, default: 0] += meters
                } else if workout.workoutActivityType == .walking {
                    walkingMetersByDay[day, default: 0] += meters
                }
            }

            // A day counts as an auto-hike (or auto-walk) when that activity is
            // more than half the day's distance.
            var hikeDates: Set<Date> = []
            var walkDates: Set<Date> = []
            for (day, total) in metersByDay where total > 0 {
                if (hikingMetersByDay[day] ?? 0) > total / 2 {
                    hikeDates.insert(day)
                } else if (walkingMetersByDay[day] ?? 0) > total / 2 {
                    walkDates.insert(day)
                }
            }

            let (weeks, days) = buildBuckets(
                metersByDay: metersByDay,
                calendar: calendar,
                currentWeekStart: currentWeekStart,
                numberOfWeeks: numberOfWeeks
            )
            weeklyMileage = weeks
            dailyMileage = days
            autoHikeDates = hikeDates
            autoWalkDates = walkDates
        } else {
            weeklyMileage = []
            dailyMileage = []
            autoHikeDates = []
            autoWalkDates = []
        }

        // MARK: Cycling

        if shouldFetchCycling {
            // Indoor and outdoor cycling both count toward the totals; indoor
            // meters are tracked separately so we can flag mostly-indoor days.
            var metersByDay: [Date: Double] = [:]
            var indoorMetersByDay: [Date: Double] = [:]
            for workout in fetchedCyclingWorkouts {
                let day = calendar.startOfDay(for: workout.startDate)
                let meters = workout.totalDistance?.doubleValue(for: .meter()) ?? 0
                metersByDay[day, default: 0] += meters
                if (workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool) == true {
                    indoorMetersByDay[day, default: 0] += meters
                }
            }

            // A day counts as auto-indoor when indoor cycling is more than half
            // its distance.
            var indoorDates: Set<Date> = []
            for (day, total) in metersByDay where total > 0 {
                if (indoorMetersByDay[day] ?? 0) > total / 2 {
                    indoorDates.insert(day)
                }
            }

            let (weeks, days) = buildBuckets(
                metersByDay: metersByDay,
                calendar: calendar,
                currentWeekStart: currentWeekStart,
                numberOfWeeks: numberOfWeeks
            )
            cyclingWeeklyMileage = weeks
            cyclingDailyMileage = days
            autoIndoorCycleDates = indoorDates
        } else {
            cyclingWeeklyMileage = []
            cyclingDailyMileage = []
            autoIndoorCycleDates = []
        }
    }

    // MARK: Private Helpers

    /// Buckets per-day distances (in meters) into daily and weekly totals for
    /// the trailing window, returning weeks in chronological order and days
    /// sorted ascending.
    private func buildBuckets(
        metersByDay: [Date: Double],
        calendar: Calendar,
        currentWeekStart: Date,
        numberOfWeeks: Int
    ) -> (weeks: [WeeklyMileage], days: [DailyMileage]) {
        var weeks: [WeeklyMileage] = []
        var days: [DailyMileage] = []

        // Build oldest-to-newest so the result is already chronological. This
        // avoids repeated front insertion and a second sort of the daily data.
        for weekOffset in (0..<numberOfWeeks).reversed() {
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

            weeks.append(WeeklyMileage(
                weekStartDate: mondayOfWeek,
                weekEndDate: endOfWeek,
                distanceInKm: weekMeters / 1000.0
            ))
        }

        return (weeks, days)
    }

    /// Predicate matching running workouts, plus hiking and/or walking when enabled.
    private func runningActivityPredicate(includeHiking: Bool, includeWalking: Bool) -> NSPredicate {
        // Predicate for running workouts (includes outdoor, treadmill, and trail)
        var predicates = [HKQuery.predicateForWorkouts(with: .running)]

        // Optionally fold hiking and walking distance into the running totals.
        if includeHiking {
            predicates.append(HKQuery.predicateForWorkouts(with: .hiking))
        }
        if includeWalking {
            predicates.append(HKQuery.predicateForWorkouts(with: .walking))
        }

        return predicates.count == 1
            ? predicates[0]
            : NSCompoundPredicate(orPredicateWithSubpredicates: predicates)
    }

    /// Fetches all workouts matching the given activity predicate overlapping the range.
    private func fetchWorkouts(
        activityPredicate: NSPredicate,
        from startDate: Date,
        to endDate: Date,
        enabled: Bool
    ) async -> [HKWorkout] {
        guard enabled else { return [] }

        // Date range predicate - no options means workouts that overlap with the range
        let datePredicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])
        let compound = NSCompoundPredicate(andPredicateWithSubpredicates: [activityPredicate, datePredicate])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(compound)],
            sortDescriptors: [],
            limit: nil
        )
        return (try? await descriptor.result(for: healthStore)) ?? []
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
