//
//  WeekUpdater.swift
//  kilog
//

import Foundation
import HealthKit
import UIKit
import WidgetKit

// MARK: - Week Updater

/// Brings the goals and the Home Screen widget up to date with new Health
/// data, also when HealthKit wakes the app in the background for a workout.
@MainActor
final class WeekUpdater {
    private let healthKitManager: HealthKitManager
    private let runGoalManager: WeeklyGoalManager
    private let cyclingGoalManager: WeeklyGoalManager
    private let settingsManager: SettingsManager
    private let store = HKHealthStore()
    private var isObserving = false

    init(healthKitManager: HealthKitManager, runGoalManager: WeeklyGoalManager,
         cyclingGoalManager: WeeklyGoalManager, settingsManager: SettingsManager) {
        self.healthKitManager = healthKitManager
        self.runGoalManager = runGoalManager
        self.cyclingGoalManager = cyclingGoalManager
        self.settingsManager = settingsManager
    }

    /// Call after every successful load of Health data.
    func healthDataRefreshed() {
        runGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
        cyclingGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.cyclingWeeklyMileage)
        updateWidget()
    }

    // MARK: Widget

    func updateWidget() {
        guard let snapshot = makeSnapshot(), snapshot != WidgetSnapshot.load() else { return }
        do {
            try snapshot.save()
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.widgetKind)
        } catch {
            print("Widget not updated: \(error)")
        }
    }

    /// Nil until this week's distances are loaded.
    func makeSnapshot() -> WidgetSnapshot? {
        guard let updated = healthKitManager.lastRefresh else { return nil }
        let run = runGoalManager.widgetWeeks(from: healthKitManager.weeklyMileage)
        let bike = cyclingGoalManager.widgetWeeks(from: healthKitManager.cyclingWeeklyMileage)
        guard run != nil || !settingsManager.includeRunning,
              bike != nil || !settingsManager.includeCycling else { return nil }
        return WidgetSnapshot(updated: updated,
                              run: settingsManager.includeRunning ? run : nil,
                              bike: settingsManager.includeCycling ? bike : nil)
    }

    // MARK: Background

    /// Asks HealthKit to wake the app when workouts change. Has to be set up on
    /// every launch, and only works once Health access has been requested.
    func observeWorkouts() async {
        guard !isObserving, await healthKitManager.hasRequestedAccess(), !isObserving else { return }
        isObserving = true
        store.execute(HKObserverQuery(sampleType: .workoutType(), predicate: nil) { @Sendable _, completion, error in
            Task { @MainActor in
                if error == nil { await self.workoutsChanged() }
                // HealthKit stops waking apps that don't call this.
                completion()
            }
        })
        try? await store.enableBackgroundDelivery(for: .workoutType(), frequency: .immediate)
    }

    private func workoutsChanged() async {
        // In the foreground the app loads its own data. While the iPhone is
        // locked nothing can be read, and the widget keeps what it has.
        guard UIApplication.shared.applicationState == .background,
              UIApplication.shared.isProtectedDataAvailable else { return }
        healthKitManager.includeActivities(from: settingsManager)
        if await healthKitManager.refreshInBackground() { healthDataRefreshed() }
    }
}

private extension WeeklyGoalManager {
    /// This week and the next as the widget shows them, or nil if `mileage`
    /// doesn't include this week.
    func widgetWeeks(from mileage: [WeeklyMileage]) -> [WidgetSnapshot.Week]? {
        let now = Date()
        guard let week = mileage.last(where: { $0.weekStartDate <= now && now < $0.weekEndDate }),
              let nextWeekEnd = Calendar.current.date(byAdding: .day, value: 7, to: week.weekEndDate) else { return nil }
        return [
            WidgetSnapshot.Week(start: week.weekStartDate, end: week.weekEndDate, distanceInKm: week.distanceInKm,
                                goal: effectiveGoal(for: week.weekStartDate),
                                streakGoal: streakGoal(for: week.weekStartDate), streak: currentStreak),
            WidgetSnapshot.Week(start: week.weekEndDate, end: nextWeekEnd, distanceInKm: 0,
                                goal: effectiveGoal(for: week.weekEndDate),
                                streakGoal: streakGoal(for: week.weekEndDate),
                                streak: streakAfterThisWeek(distanceInKm: week.distanceInKm))
        ]
    }
}
