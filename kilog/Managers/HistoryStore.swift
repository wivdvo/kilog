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

/// Loads workouts older than the Overview's window and, only while a heart
/// rate card is shown, each workout's average heart rate. Nothing loads until
/// the History tab asks. A full history takes well under a second to read, so
/// results simply live in memory for the session: no paging, no disk cache.
@MainActor
@Observable
final class HistoryStore {
    enum HeartRateAccess { case unknown, needsRequest, ready }

    var olderWorkouts: [ActivityMode: [WorkoutSummary]] = [:]
    // Average bpm per workout, filled newest first.
    var heartRates: [UUID: Double] = [:]
    var heartRateAccess: HeartRateAccess = .unknown
    var isLoading = false
    var error: Error?
    // Kept apart from `error`, which is about loading workouts.
    var heartRateAccessError: Error?

    @ObservationIgnored private var loadedConfiguration: HistoryConfiguration?
    @ObservationIgnored private let coordinator = RefreshCoordinator<HistoryConfiguration>()
    @ObservationIgnored private var heartRateTargets: [WorkoutSummary] = []
    // Workouts already asked for heart rate, including ones that had none.
    @ObservationIgnored private var heartRateChecked: Set<UUID> = []
    @ObservationIgnored private var heartRateTask: Task<Void, Never>?
    @ObservationIgnored private let queryWorkouts: (NSPredicate, Date, Date) async throws -> [HKWorkout]
    // Average bpm during a workout, from the workout's own source only or from any source.
    @ObservationIgnored private let averageHeartRate: (_ workout: WorkoutSummary, _ ownSourceOnly: Bool) async throws -> Double?
    @ObservationIgnored private let heartRateAuthorizationStatus: () async throws -> HKAuthorizationRequestStatus
    @ObservationIgnored private let requestHeartRateAuthorization: () async throws -> Void

    init(
        queryWorkouts: ((NSPredicate, Date, Date) async throws -> [HKWorkout])? = nil,
        averageHeartRate: ((WorkoutSummary, Bool) async throws -> Double?)? = nil,
        heartRateAuthorizationStatus: (() async throws -> HKAuthorizationRequestStatus)? = nil,
        requestHeartRateAuthorization: (() async throws -> Void)? = nil
    ) {
        let store = HKHealthStore()
        // Heart rate is requested separately from the app's main read types so
        // the Overview never asks for access again because of this tab.
        let heartRate: Set<HKObjectType> = [HKQuantityType(.heartRate)]
        self.queryWorkouts = queryWorkouts ?? HealthKitManager.workoutQuery(store)
        self.averageHeartRate = averageHeartRate ?? { workout, ownSourceOnly in
            var predicates = [HKQuery.predicateForSamples(withStart: workout.start, end: workout.end, options: [])]
            if ownSourceOnly {
                guard let source = workout.source else { return nil }
                predicates.append(HKQuery.predicateForObjects(from: source))
            }
            let statistics = try await HKStatisticsQueryDescriptor(
                predicate: .quantitySample(
                    type: HKQuantityType(.heartRate),
                    predicate: NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
                ),
                options: .discreteAverage
            ).result(for: store)
            return statistics?.averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        }
        self.heartRateAuthorizationStatus = heartRateAuthorizationStatus ?? {
            try await store.statusForAuthorizationRequest(toShare: [], read: heartRate)
        }
        self.requestHeartRateAuthorization = requestHeartRateAuthorization ?? {
            try await store.requestAuthorization(toShare: [], read: heartRate)
        }
    }

    func cancel() {
        coordinator.cancel()
        heartRateTask?.cancel()
        heartRateTask = nil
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

    // MARK: Heart Rate

    func checkHeartRateAccess() async {
        guard let status = try? await heartRateAuthorizationStatus() else { return }
        switch status {
        case .unnecessary: heartRateAccess = .ready
        case .shouldRequest: heartRateAccess = .needsRequest
        default: heartRateAccess = .unknown
        }
    }

    func requestHeartRateAccess() async {
        do {
            try await requestHeartRateAuthorization()
            // Anything checked before access was granted read as empty.
            heartRateChecked = []
            heartRateAccess = .ready
            heartRateAccessError = nil
        } catch {
            heartRateAccessError = error
        }
    }

    /// Fills `heartRates` for `workouts`, newest first, asking HealthKit about
    /// each workout once. Overlapping calls share one pass, which picks up the
    /// latest targets before it finishes.
    func loadHeartRates(for workouts: [WorkoutSummary]) async {
        heartRateTargets = workouts
        guard heartRateAccess == .ready else { return }
        if let running = heartRateTask {
            await running.value
            return
        }
        let task = Task { await self.fillHeartRates() }
        heartRateTask = task
        await task.value
        if heartRateTask == task { heartRateTask = nil }
    }

    private func fillHeartRates() async {
        while !Task.isCancelled {
            let pending = heartRateTargets
                .filter { !heartRateChecked.contains($0.id) }
                .sorted { $0.start > $1.start }
                .prefix(50)
            guard !pending.isEmpty else { return }

            // Publish once per batch so charts redraw a few times, not per run.
            var checked: Set<UUID> = []
            var found: [UUID: Double] = [:]
            var failed = false
            for workout in pending where !Task.isCancelled {
                do {
                    // Prefer the recording device's own samples; fall back to
                    // any source only when it wrote none.
                    var bpm = try await averageHeartRate(workout, true)
                    if bpm == nil { bpm = try await averageHeartRate(workout, false) }
                    checked.insert(workout.id)
                    if let bpm { found[workout.id] = bpm }
                } catch {
                    // E.g. Health data is locked; these runs are retried next time.
                    failed = true
                    break
                }
            }
            heartRateChecked.formUnion(checked)
            if !found.isEmpty { heartRates.merge(found) { $1 } }
            if failed { return }
        }
    }
}
