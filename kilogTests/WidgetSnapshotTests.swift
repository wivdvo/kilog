import Foundation
import HealthKit
import Testing
@testable import kilog

@MainActor
final class WidgetSnapshotTests {
    // Every test gets its own storage keys, so real goals are never touched.
    private let namespace = "test-" + UUID().uuidString

    deinit {
        for key in ["weeklyGoals", "completedWeeksDefaultOnly", "completedWeeksEffective",
                    "defaultWeeklyGoal", "defaultGoalHistory", "streakUsesDefaultGoalOnly"].map({ $0 + "_" + namespace }) {
            UserDefaults.standard.removeObject(forKey: key)
            NSUbiquitousKeyValueStore.default.removeObject(forKey: key)
        }
    }

    private func monday(weeksFromNow weeks: Int) -> Date {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
        return calendar.date(byAdding: .weekOfYear, value: weeks, to: thisWeek)!
    }

    private func run(on day: Date, km: Double) -> HKWorkout {
        HKWorkout(activityType: .running, start: day, end: day.addingTimeInterval(1), duration: 1,
                  totalEnergyBurned: nil, totalDistance: HKQuantity(unit: .meter(), doubleValue: km * 1000), metadata: nil)
    }

    /// Two earlier weeks of 45 km with a goal of 40, and `km` this week.
    private func makeSnapshot(thisWeek km: Double, configure: (WeeklyGoalManager) -> Void = { _ in }) async throws -> WidgetSnapshot {
        let workouts = [run(on: monday(weeksFromNow: -2), km: 45), run(on: monday(weeksFromNow: -1), km: 45),
                        run(on: monday(weeksFromNow: 0), km: km)]
        let health = HealthKitManager(healthAvailable: { true }, authorizationStatus: { .unnecessary },
                                      queryWorkouts: { _, _, _ in workouts })
        let goals = WeeklyGoalManager(namespace: namespace)
        for week in [-2, -1, 0] { goals.setGoal(for: monday(weeksFromNow: week), goal: 40) }
        configure(goals)
        let settings = SettingsManager()
        let updater = WeekUpdater(healthKitManager: health, runGoalManager: goals,
                                  cyclingGoalManager: WeeklyGoalManager(namespace: namespace + "-bike"),
                                  settingsManager: settings)
        #expect(updater.makeSnapshot() == nil)
        await health.activate()
        goals.assessCompletedWeeks(weeklyMileage: health.weeklyMileage)
        return try #require(updater.makeSnapshot())
    }

    @Test func showsTheSameNumbersAsTheApp() async throws {
        let snapshot = try await makeSnapshot(thisWeek: 25)
        let week = try #require(snapshot.week(at: Date(), for: .run))
        #expect(week.distanceInKm == 25)
        #expect(week.goal == 40)
        #expect(week.streakGoal == 40)
        #expect(week.streak == 2)
        #expect(!snapshot.isOld(at: Date(), in: week))
    }

    @Test func aNewWeekStartsAtZeroAndEndsAMissedStreak() async throws {
        let snapshot = try await makeSnapshot(thisWeek: 25) { $0.setGoal(for: self.monday(weeksFromNow: 1), goal: 50) }
        let nextMonday = monday(weeksFromNow: 1)
        let week = try #require(snapshot.week(at: nextMonday, for: .run))
        #expect(week.distanceInKm == 0)
        #expect(week.goal == 50)
        #expect(week.streak == 0)
        #expect(snapshot.isOld(at: nextMonday, in: week))
        #expect(snapshot.week(at: monday(weeksFromNow: 2), for: .run) == nil)
        #expect(snapshot.changes(after: Date()).contains(nextMonday))
    }

    @Test func aNewWeekExtendsTheStreakOnceTheGoalIsMet() async throws {
        let snapshot = try await makeSnapshot(thisWeek: 40)
        #expect(snapshot.week(at: Date(), for: .run)?.streak == 2)
        #expect(snapshot.week(at: monday(weeksFromNow: 1), for: .run)?.streak == 3)
    }

    @Test func aWeekWithoutAGoalKeepsTheStreak() async throws {
        let snapshot = try await makeSnapshot(thisWeek: 5) { $0.setGoal(for: Date(), goal: nil) }
        #expect(snapshot.week(at: Date(), for: .run)?.goal == nil)
        #expect(snapshot.week(at: monday(weeksFromNow: 1), for: .run)?.streak == 2)
    }

    @Test func theStreakGoalIsTheDefaultWhenTheStreakUsesThat() async throws {
        let snapshot = try await makeSnapshot(thisWeek: 25) {
            $0.defaultWeeklyGoal = 20
            $0.streakUsesDefaultGoalOnly = true
        }
        let week = try #require(snapshot.week(at: Date(), for: .run))
        #expect(week.goal == 40)
        #expect(week.streakGoal == 20)
    }

    @Test func showsTheOtherActivityWhenTheChosenOneIsOff() {
        let snapshot = WidgetSnapshot(updated: Date(), run: nil, bike: [])
        #expect(snapshot.shownActivity(for: .run) == .bike)
        #expect(snapshot.shownActivity(for: .bike) == .bike)
    }

    @Test func survivesSavingAndLoading() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let snapshot = try await makeSnapshot(thisWeek: 25.3)
        try snapshot.save(to: file)
        #expect(WidgetSnapshot.load(from: file) == snapshot)
        #expect(WidgetSnapshot.load(from: file.appending(path: "missing")) == nil)
    }
}
