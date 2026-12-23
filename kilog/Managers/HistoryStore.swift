//
//  HistoryStore.swift
//  kilog
//

import Foundation
import HealthKit
import Observation

/// What the History tab loads. Older workouts stop where the Overview's window
/// begins (`end`), so the two never overlap and nothing is fetched twice.
struct HistoryConfiguration: Equatable {
    let includeRunning: Bool
    let includeCycling: Bool
    let includeHiking: Bool
    let includeWalking: Bool
    let end: Date
}

extension HistoryConfiguration {
    /// Nil until the Overview's weeks have loaded.
    init?(healthKitManager: HealthKitManager, settingsManager: SettingsManager) {
        guard healthKitManager.isAuthorized, let end = healthKitManager.windowStart else { return nil }
        self.init(
            includeRunning: settingsManager.includeRunning,
            includeCycling: settingsManager.includeCycling,
            includeHiking: settingsManager.includeHiking,
            includeWalking: settingsManager.includeWalking,
            end: end
        )
    }
}

// MARK: - History Store

/// Loads workouts older than the Overview's window. Nothing loads until a tab
/// asks. A full history takes well under a second to read, so results simply
/// live in memory for the session: no paging, no disk cache.
@MainActor
@Observable
final class HistoryStore {
    var olderWorkouts: [ActivityMode: [WorkoutSummary]] = [:]
    var isLoading = false
    var error: Error?

    @ObservationIgnored private var loadedConfiguration: HistoryConfiguration?
    @ObservationIgnored private let coordinator = RefreshCoordinator<HistoryConfiguration>()
    @ObservationIgnored private let queryWorkouts: (NSPredicate, Date, Date) async throws -> [HKWorkout]

    init(queryWorkouts: ((NSPredicate, Date, Date) async throws -> [HKWorkout])? = nil) {
        self.queryWorkouts = queryWorkouts ?? HealthKitManager.workoutQuery(HKHealthStore())
    }

    func cancel() {
        coordinator.cancel()
        isLoading = false
    }

    // MARK: Workouts

    /// Loads every workout starting before `configuration.end`, one query per
    /// activity. Repeating a loaded configuration does nothing.
    func load(_ configuration: HistoryConfiguration) async {
        guard configuration != loadedConfiguration else {
            // These workouts are loaded, so an error from another configuration no longer applies.
            error = nil
            return
        }
        _ = await coordinator.run(configuration: configuration) {
            self.isLoading = true
            do {
                let workouts = try await self.fetch(configuration)
                try Task.checkCancellation()
                self.olderWorkouts = workouts
                self.loadedConfiguration = configuration
                self.error = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error
            }
            guard !Task.isCancelled else { return }
            self.isLoading = false
        }
    }

    /// Reads the workouts again even if this configuration is already loaded.
    func reload(_ configuration: HistoryConfiguration) async {
        loadedConfiguration = nil
        await load(configuration)
    }

    private func fetch(_ configuration: HistoryConfiguration) async throws -> [ActivityMode: [WorkoutSummary]] {
        let runningPredicate = HealthKitManager.runningActivityPredicate(
            includeHiking: configuration.includeHiking,
            includeWalking: configuration.includeWalking
        )
        async let runs = fetchWorkouts(runningPredicate, before: configuration.end,
                                       enabled: configuration.includeRunning)
        async let rides = fetchWorkouts(HKQuery.predicateForWorkouts(with: .cycling), before: configuration.end,
                                        enabled: configuration.includeCycling)
        let (fetchedRuns, fetchedRides) = try await (runs, rides)

        var result: [ActivityMode: [WorkoutSummary]] = [:]
        if configuration.includeRunning { result[.run] = fetchedRuns }
        if configuration.includeCycling { result[.bike] = fetchedRides }
        return result
    }

    // Range queries also match workouts that start before `end` but finish
    // after it. Those are History's; anything starting later is the Overview's.
    private func fetchWorkouts(_ predicate: NSPredicate, before end: Date, enabled: Bool) async throws -> [WorkoutSummary] {
        guard enabled else { return [] }
        return try await queryWorkouts(predicate, .distantPast, end)
            .withoutDuplicates()
            .filter { $0.startDate < end }
            .map(WorkoutSummary.init)
    }
}
