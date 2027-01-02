import Foundation
import HealthKit
import Testing
@testable import kilog

@MainActor
struct StartupTests {
    private enum Failure: Error { case unavailable }

    private func workout(km: Double = 12) -> HKWorkout {
        HKWorkout(activityType: .running, start: Date().addingTimeInterval(-3600),
                  end: Date(), duration: 3600, totalEnergyBurned: nil,
                  totalDistance: HKQuantity(unit: .meter(), doubleValue: km * 1000),
                  metadata: nil)
    }

    @Test func coldLaunchChecksStatusWithoutPresentingPermissionSheet() async {
        var prompts = 0
        let sample = workout()
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            authorize: { prompts += 1 }, queryWorkouts: { _, _, _ in [sample] })
        manager.includeCycling = false
        #expect(manager.accessState == .checking)
        #expect(!manager.hasLoadedOnce)
        await manager.activate()
        #expect(prompts == 0)
        #expect(manager.hasLoadedOnce)
        #expect(manager.weeklyMileage.last?.distanceInKm == 12)
    }

    @Test func firstInstallWaitsForExplicitPermissionAction() async {
        var prompts = 0
        var queries = 0
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .shouldRequest },
            authorize: { prompts += 1 }, queryWorkouts: { _, _, _ in queries += 1; return [] })
        manager.includeCycling = false
        await manager.activate()
        #expect(manager.accessState == .needsRequest)
        #expect(prompts == 0)
        #expect(queries == 0)
        #expect(await manager.requestAuthorization())
        #expect(prompts == 1)
        #expect(manager.hasLoadedOnce)
    }

    @Test func failedResumePreservesDistancesAndDoesNotAssessGoals() async {
        var fail = false
        let sample = workout()
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            queryWorkouts: { _, _, _ in
                if fail { throw Failure.unavailable }
                return [sample]
            })
        manager.includeCycling = false
        await manager.activate()
        let revision = manager.refreshRevision
        fail = true
        #expect(await manager.refreshData() == false)
        #expect(manager.weeklyMileage.last?.distanceInKm == 12)
        #expect(manager.hasLoadedOnce)
        #expect(manager.refreshError != nil)
        #expect(manager.refreshRevision == revision)
        #expect(!manager.isLoading)
        fail = false
        await manager.activate()
        #expect(manager.refreshError == nil)
        #expect(manager.refreshRevision == revision + 1)
    }

    @Test func partialFailurePublishesNeitherActivity() async {
        var calls = 0
        let sample = workout()
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            queryWorkouts: { _, _, _ in
                calls += 1
                if calls == 2 { throw Failure.unavailable }
                return [sample]
            })
        manager.accessState = .ready
        #expect(await manager.refreshData() == false)
        #expect(manager.weeklyMileage.isEmpty)
        #expect(manager.cyclingWeeklyMileage.isEmpty)
        #expect(!manager.hasLoadedOnce)
        #expect(manager.refreshRevision == 0)
    }

    @Test func backgroundedQueryCannotOverwriteFreshResume() async {
        let started = StartupGate()
        let release = StartupGate()
        var calls = 0
        let oldSample = workout(km: 5)
        let newSample = workout(km: 17)
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            queryWorkouts: { _, _, _ in
                calls += 1
                if calls == 1 {
                    started.open()
                    await release.wait()
                    return [oldSample]
                }
                return [newSample]
            })
        manager.includeCycling = false
        let coldLaunch = Task { await manager.activate() }
        await started.wait()
        manager.enterBackground()
        await manager.activate()
        #expect(manager.weeklyMileage.last?.distanceInKm == 17)
        release.open()
        await coldLaunch.value
        #expect(manager.weeklyMileage.last?.distanceInKm == 17)
        #expect(manager.refreshRevision == 1)
        #expect(!manager.isLoading)
    }

    @Test func statusFailureDoesNotPretendPermissionIsNeeded() async {
        let manager = HealthKitManager(
            healthAvailable: { true },
            authorizationStatus: { throw Failure.unavailable })
        await manager.activate()
        #expect(manager.accessState == .failed)
        #expect(!manager.hasLoadedOnce)
        #expect(manager.authorizationError != nil)
    }

    @Test func unavailableHealthDoesNotStayLoading() async {
        let manager = HealthKitManager(healthAvailable: { false })
        await manager.activate()
        #expect(manager.accessState == .unavailable)
        #expect(!manager.isLoading)
    }

    @Test func successfulEmptyReadCanReplacePreviouslyLoadedData() async {
        var empty = false
        let sample = workout()
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            queryWorkouts: { _, _, _ in empty ? [] : [sample] })
        manager.includeCycling = false
        await manager.activate()
        empty = true
        #expect(await manager.refreshData())
        #expect(manager.weeklyMileage.last?.distanceInKm == 0)
        #expect(manager.refreshError == nil)
    }

    @Test func permissionCompletionAfterBackgroundAndResumeStillLoads() async {
        let started = StartupGate()
        let release = StartupGate()
        var prompts = 0
        let sample = workout()
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .shouldRequest },
            authorize: {
                prompts += 1
                started.open()
                await release.wait()
            }, queryWorkouts: { _, _, _ in [sample] })
        manager.includeCycling = false
        await manager.activate()
        let request = Task { await manager.requestAuthorization() }
        await started.wait()
        #expect(await manager.requestAuthorization() == false)
        manager.enterBackground()
        await manager.activate()
        release.open()
        #expect(await request.value)
        #expect(prompts == 1)
        #expect(manager.hasLoadedOnce)
    }

    @Test func permissionCompletionInBackgroundDefersQueriesUntilResume() async {
        let started = StartupGate()
        let release = StartupGate()
        var status: HKAuthorizationRequestStatus = .shouldRequest
        var queries = 0
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { status },
            authorize: {
                started.open()
                await release.wait()
                status = .unnecessary
            }, queryWorkouts: { _, _, _ in queries += 1; return [] })
        manager.includeCycling = false
        await manager.activate()
        let request = Task { await manager.requestAuthorization() }
        await started.wait()
        manager.enterBackground()
        release.open()
        #expect(await request.value == false)
        #expect(queries == 0)
        await manager.activate()
        // The runs and the strength workouts.
        #expect(queries == 2)
        #expect(manager.hasLoadedOnce)
    }

    @Test func recentWorkoutsCoverOnlyTheOverviewWindow() async {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let monday = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
        let windowStart = calendar.date(byAdding: .day, value: -105, to: monday)!
        let inside = workout()
        // Overlaps the window but starts before it, so it belongs to History.
        let straddling = HKWorkout(activityType: .running, start: windowStart.addingTimeInterval(-1800),
                                   end: windowStart.addingTimeInterval(1800), duration: 3600,
                                   totalEnergyBurned: nil,
                                   totalDistance: HKQuantity(unit: .meter(), doubleValue: 8000), metadata: nil)
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            queryWorkouts: { _, _, _ in [inside, straddling] })
        manager.includeCycling = false
        await manager.activate()
        #expect(manager.windowStart == windowStart)
        #expect(manager.recentWorkouts[.run]?.map(\.id) == [inside.uuid])
        #expect(manager.recentWorkouts[.run]?.first?.distanceKm == 12)
        #expect(manager.recentWorkouts[.bike] == nil)
    }

    @Test func runSavedTwiceCountsOnceInEveryTotal() async {
        let sample = workout()
        let copy = HKWorkout(activityType: .running, start: sample.startDate, end: sample.endDate,
                             duration: sample.duration, totalEnergyBurned: nil,
                             totalDistance: sample.totalDistance, metadata: nil)
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            queryWorkouts: { _, _, _ in [sample, copy] })
        await manager.activate()
        #expect(manager.weeklyMileage.last?.distanceInKm == 12)
        #expect(manager.dailyMileage.map(\.distanceInKm).max() == 12)
        #expect(manager.recentWorkouts[.run]?.count == 1)
        #expect(manager.cyclingWeeklyMileage.last?.distanceInKm == 12)
        #expect(manager.recentWorkouts[.bike]?.count == 1)
    }

    @Test func onlyALoadWithoutAnyDistanceCountsAsFindingNone() async {
        var samples: [HKWorkout] = []
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            queryWorkouts: { _, _, _ in samples })
        #expect(!manager.foundNoDistance)
        await manager.activate()
        #expect(manager.foundNoDistance)
        samples = [workout(km: 0)]
        await manager.activate()
        #expect(manager.foundNoDistance)
        samples = [workout()]
        await manager.activate()
        #expect(!manager.foundNoDistance)
    }

    @Test func oneActivityWithDistanceIsEnoughToHaveFoundSome() {
        let monday = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func week(_ km: Double) -> WeeklyMileage {
            WeeklyMileage(weekStartDate: monday, weekEndDate: monday.addingTimeInterval(7 * 86_400), distanceInKm: km)
        }
        let manager = HealthKitManager(healthAvailable: { true })
        manager.weeklyMileage = [week(0)]
        manager.cyclingWeeklyMileage = [week(30)]
        #expect(!manager.foundNoDistance)
        manager.cyclingWeeklyMileage = [week(0)]
        #expect(manager.foundNoDistance)
    }

    @Test func turningOffEveryActivityIsNotFindingNone() async {
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            queryWorkouts: { _, _, _ in [] })
        manager.includeRunning = false
        manager.includeCycling = false
        await manager.activate()
        #expect(manager.hasLoadedOnce)
        #expect(!manager.foundNoDistance)
    }

    @Test func transientColdLoadFailureRetriesAndRecovers() async {
        var calls = 0
        let sample = workout()
        let manager = HealthKitManager(
            healthAvailable: { true }, authorizationStatus: { .unnecessary },
            queryWorkouts: { _, _, _ in
                calls += 1
                if calls == 1 { throw Failure.unavailable }
                return [sample]
            })
        manager.includeCycling = false
        await manager.activate()
        // The failed one, then the runs and the strength workouts.
        #expect(calls == 3)
        #expect(manager.hasLoadedOnce)
        #expect(manager.refreshError == nil)
    }
}

@MainActor
private final class StartupGate {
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
