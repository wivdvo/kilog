import Foundation
import HealthKit
import Testing
@testable import kilog

@MainActor
struct HistoryStoreTests {
    private enum Failure: Error { case unavailable }

    private let end = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func config(running: Bool = true, cycling: Bool = true, hiking: Bool = true,
                        end: Date? = nil) -> HistoryConfiguration {
        HistoryConfiguration(includeRunning: running, includeCycling: cycling, includeHiking: hiking,
                             includeWalking: false, end: end ?? self.end)
    }

    private func workout(_ type: HKWorkoutActivityType = .running, startingAt start: Date,
                         km: Double = 10) -> HKWorkout {
        HKWorkout(activityType: type, start: start, end: start.addingTimeInterval(3600), duration: 3600,
                  totalEnergyBurned: nil,
                  totalDistance: HKQuantity(unit: .meter(), doubleValue: km * 1000), metadata: nil)
    }

    @Test func loadsWorkoutsStartingBeforeTheOverviewWindowOnce() async {
        var calls: [(start: Date, end: Date)] = []
        let older = workout(startingAt: end.addingTimeInterval(-86_400 * 400))
        let straddling = workout(startingAt: end.addingTimeInterval(-1800))
        let inside = workout(startingAt: end.addingTimeInterval(3600))
        let store = HistoryStore(queryWorkouts: { _, start, end in
            calls.append((start, end))
            return [older, straddling, inside]
        })
        await store.load(config(cycling: false))
        await store.load(config(cycling: false))
        #expect(calls.count == 1)
        #expect(calls.first?.end == end)
        #expect(store.olderWorkouts[.run]?.map(\.id) == [older.uuid, straddling.uuid])
        #expect(store.olderWorkouts[.bike] == nil)
        #expect(!store.isLoading)
    }

    @Test func runSavedTwiceIsLoadedOnce() async {
        let start = end.addingTimeInterval(-86_400)
        let run = workout(startingAt: start)
        let copy = workout(startingAt: start)
        let other = workout(startingAt: start.addingTimeInterval(7200))
        let store = HistoryStore(queryWorkouts: { _, _, _ in [run, copy, other] })
        await store.load(config())
        #expect(store.olderWorkouts[.run]?.map(\.start) == [start, other.startDate])
        #expect(store.olderWorkouts[.bike]?.count == 2)
    }

    @Test func reloadReadsLoadedWorkoutsAgain() async {
        var workouts = [workout(startingAt: end.addingTimeInterval(-86_400))]
        let store = HistoryStore(queryWorkouts: { _, _, _ in workouts })
        await store.load(config(cycling: false))
        workouts.append(workout(startingAt: end.addingTimeInterval(-2 * 86_400)))
        await store.load(config(cycling: false))
        #expect(store.olderWorkouts[.run]?.count == 1)
        await store.reload(config(cycling: false))
        #expect(store.olderWorkouts[.run]?.count == 2)
    }

    @Test func failedReloadKeepsWorkoutsAndTheNextLoadRetries() async {
        var fail = false
        var calls = 0
        let run = workout(startingAt: end.addingTimeInterval(-86_400))
        let store = HistoryStore(queryWorkouts: { _, _, _ in
            calls += 1
            if fail { throw Failure.unavailable }
            return [run]
        })
        await store.load(config(cycling: false))
        fail = true
        await store.reload(config(cycling: false))
        #expect(store.error != nil)
        #expect(store.olderWorkouts[.run]?.count == 1)
        fail = false
        await store.load(config(cycling: false))
        #expect(store.error == nil)
        #expect(calls == 3)
    }

    @Test func changedSettingsReplaceTheLoadedWorkouts() async {
        var includeHike = false
        let run = workout(startingAt: end.addingTimeInterval(-86_400))
        let hike = workout(.hiking, startingAt: end.addingTimeInterval(-2 * 86_400))
        let store = HistoryStore(queryWorkouts: { _, _, _ in includeHike ? [run, hike] : [run] })
        await store.load(config(cycling: false, hiking: false))
        includeHike = true
        await store.load(config(cycling: false, hiking: true))
        #expect(store.olderWorkouts[.run]?.count == 2)
    }

    @Test func failedLoadKeepsPreviousWorkoutsAndCanBeRetried() async {
        var fail = false
        let run = workout(startingAt: end.addingTimeInterval(-86_400))
        let store = HistoryStore(queryWorkouts: { _, _, _ in
            if fail { throw Failure.unavailable }
            return [run]
        })
        await store.load(config(cycling: false))
        fail = true
        let nextWeek = config(cycling: false, end: end.addingTimeInterval(7 * 86_400))
        await store.load(nextWeek)
        #expect(store.error != nil)
        #expect(store.olderWorkouts[.run]?.count == 1)
        #expect(!store.isLoading)
        fail = false
        await store.load(nextWeek)
        #expect(store.error == nil)
    }

    @Test func cancelledLoadPublishesNothingAndResumesLater() async {
        let started = Gate()
        let release = Gate()
        var calls = 0
        let run = workout(startingAt: end.addingTimeInterval(-86_400))
        let store = HistoryStore(queryWorkouts: { _, _, _ in
            calls += 1
            if calls == 1 {
                started.open()
                await release.wait()
            }
            return [run]
        })
        let first = Task { await store.load(config(cycling: false)) }
        await started.wait()
        store.cancel()
        release.open()
        await first.value
        #expect(store.olderWorkouts.isEmpty)
        #expect(!store.isLoading)
        await store.load(config(cycling: false))
        #expect(store.olderWorkouts[.run]?.count == 1)
    }

    // MARK: Heart rate

    private func summary(_ daysAgo: Double) -> WorkoutSummary {
        WorkoutSummary(start: end.addingTimeInterval(-86_400 * daysAgo), type: .running,
                       distanceKm: 10, duration: 3600)
    }

    @Test func heartRatePrefersTheWorkoutsOwnSource() async {
        let own = summary(1)
        let fallback = summary(2)
        let store = HistoryStore(
            averageHeartRate: { workout, ownSourceOnly in
                if workout.id == own.id { return ownSourceOnly ? 150 : 170 }
                return ownSourceOnly ? nil : 140
            },
            heartRateAuthorizationStatus: { .unnecessary })
        await store.checkHeartRateAccess()
        await store.loadHeartRates(for: [own, fallback])
        #expect(store.heartRates == [own.id: 150, fallback.id: 140])
    }

    @Test func heartRatesWaitForAccessAndAreQueriedOncePerWorkout() async {
        var queried: [Date] = []
        let older = summary(3)
        let newer = summary(1)
        let store = HistoryStore(
            averageHeartRate: { workout, ownSourceOnly in
                if ownSourceOnly { queried.append(workout.start) }
                return nil
            },
            heartRateAuthorizationStatus: { .shouldRequest },
            requestHeartRateAuthorization: {})
        await store.checkHeartRateAccess()
        await store.loadHeartRates(for: [older, newer])
        #expect(store.heartRateAccess == .needsRequest)
        #expect(queried.isEmpty)
        await store.requestHeartRateAccess()
        await store.loadHeartRates(for: [older, newer])
        await store.loadHeartRates(for: [older, newer])
        // Newest first, so the default (recent) window fills in first.
        #expect(queried == [newer.start, older.start])
    }

    @Test func failedHeartRateRequestIsNotAWorkoutErrorAndCanBeRetried() async {
        var fail = true
        let store = HistoryStore(
            queryWorkouts: { _, _, _ in [] },
            heartRateAuthorizationStatus: { .shouldRequest },
            requestHeartRateAuthorization: { if fail { throw Failure.unavailable } })
        await store.load(config())
        await store.checkHeartRateAccess()
        await store.requestHeartRateAccess()
        #expect(store.error == nil)
        #expect(store.heartRateAccessError != nil)
        #expect(store.heartRateAccess == .needsRequest)
        fail = false
        await store.requestHeartRateAccess()
        #expect(store.heartRateAccessError == nil)
        #expect(store.heartRateAccess == .ready)
    }

    @Test func returningToLoadedSettingsClearsAnotherSettingsError() async {
        var fail = false
        let store = HistoryStore(queryWorkouts: { _, _, _ in
            if fail { throw Failure.unavailable }
            return []
        })
        await store.load(config(hiking: true))
        fail = true
        await store.load(config(hiking: false))
        #expect(store.error != nil)
        await store.load(config(hiking: true))
        #expect(store.error == nil)
    }
}

@MainActor
private final class Gate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if !opened { await withCheckedContinuation { waiters.append($0) } }
    }
    func open() {
        opened = true
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume() }
    }
}
