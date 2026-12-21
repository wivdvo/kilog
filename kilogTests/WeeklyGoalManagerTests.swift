import Foundation
import Testing
@testable import kilog

@MainActor
final class WeeklyGoalManagerTests {
    // Every test gets its own storage keys, so real goals are never touched.
    private let namespace = "test-" + UUID().uuidString
    private nonisolated static let keys = ["weeklyGoals", "completedWeeksDefaultOnly", "completedWeeksEffective",
                               "defaultWeeklyGoal", "defaultGoalHistory", "streakUsesDefaultGoalOnly"]

    deinit {
        for key in Self.keys.map({ $0 + "_" + namespace }) {
            UserDefaults.standard.removeObject(forKey: key)
            NSUbiquitousKeyValueStore.default.removeObject(forKey: key)
        }
    }

    private func makeManager() -> WeeklyGoalManager { WeeklyGoalManager(namespace: namespace) }

    private func monday(weeksAgo: Int) -> Date {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
        return calendar.date(byAdding: .weekOfYear, value: -weeksAgo, to: thisWeek)!
    }

    /// Weekly totals ending last week, oldest first.
    private func weeks(_ distances: [Double]) -> [WeeklyMileage] {
        distances.enumerated().map { index, km in
            let start = monday(weeksAgo: distances.count - index)
            return WeeklyMileage(weekStartDate: start,
                                 weekEndDate: Calendar.current.date(byAdding: .day, value: 7, to: start)!,
                                 distanceInKm: km)
        }
    }

    /// A manager whose default goal has been `goal` for as long as it is known.
    private func managerWithLongstandingDefault(_ goal: Double) -> WeeklyGoalManager {
        UserDefaults.standard.set(goal, forKey: "defaultWeeklyGoal_" + namespace)
        return makeManager()
    }

    @Test func changingTheDefaultGoalKeepsEarlierResults() {
        let mileage = weeks([42, 45, 41, 50])
        let manager = managerWithLongstandingDefault(40)
        manager.assessCompletedWeeks(weeklyMileage: mileage)
        #expect(manager.currentStreak == 4)

        for goal in [45, 60, nil] as [Double?] {
            manager.defaultWeeklyGoal = goal
            manager.assessCompletedWeeks(weeklyMileage: mileage)
            #expect(manager.currentStreak == 4)
            #expect(manager.longestStreak == 4)
            #expect(manager.effectiveGoal(for: monday(weeksAgo: 1)) == 40)
            #expect(manager.effectiveGoal(for: Date()) == goal)
        }
        // And after a relaunch.
        #expect(makeManager().effectiveGoal(for: monday(weeksAgo: 1)) == 40)
    }

    @Test func settingADefaultGoalForTheFirstTimeDoesNotCreateMisses() {
        let mileage = weeks([30, 10, 30])
        let manager = makeManager()
        manager.setGoal(for: monday(weeksAgo: 3), goal: 25)
        manager.setGoal(for: monday(weeksAgo: 1), goal: 25)
        manager.assessCompletedWeeks(weeklyMileage: mileage)
        #expect(manager.currentStreak == 2)
        manager.defaultWeeklyGoal = 40
        manager.assessCompletedWeeks(weeklyMileage: mileage)
        #expect(manager.currentStreak == 2)
    }

    @Test func eachWeekIsJudgedByTheDefaultGoalOfItsTime() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        UserDefaults.standard.set(
            ["0000-00-00": 20.0, formatter.string(from: monday(weeksAgo: 2)): 40.0],
            forKey: "defaultGoalHistory_" + namespace)
        let manager = managerWithLongstandingDefault(40)
        manager.streakUsesDefaultGoalOnly = true
        manager.assessCompletedWeeks(weeklyMileage: weeks([25, 25, 45, 45]))
        #expect(manager.defaultGoal(for: monday(weeksAgo: 3)) == 20)
        #expect(manager.defaultGoal(for: monday(weeksAgo: 2)) == 40)
        #expect(manager.currentStreak == 4)
    }

    @Test func lateDistanceStillCountsTowardAPastWeek() {
        let manager = managerWithLongstandingDefault(40)
        manager.assessCompletedWeeks(weeklyMileage: weeks([41, 35]))
        #expect(manager.currentStreak == 0)
        manager.defaultWeeklyGoal = 60
        manager.assessCompletedWeeks(weeklyMileage: weeks([41, 42]))
        #expect(manager.currentStreak == 2)
    }

    @Test func anOldMissedWeekKeepsBreakingTheStreak() {
        let manager = makeManager()
        for week in 1...25 { manager.setGoal(for: monday(weeksAgo: week), goal: 30) }
        var distances = Array(repeating: 35.0, count: 25)
        distances[5] = 10 // 20 weeks ago
        manager.assessCompletedWeeks(weeklyMileage: weeks(distances))
        #expect(manager.currentStreak == 19)
        // Relaunching used to delete goals older than 16 weeks.
        let relaunched = makeManager()
        #expect(relaunched.currentStreak == 19)
        #expect(relaunched.longestStreak == 19)
    }

    @Test func removedGoalsStayStoredAsZeroSoTheRemovalSyncs() {
        let manager = managerWithLongstandingDefault(40)
        manager.setGoal(for: Date(), goal: 50)
        manager.setGoal(for: Date(), goal: nil)
        manager.defaultWeeklyGoal = nil
        #expect(manager.getGoal(for: Date()) == nil)
        #expect(manager.effectiveGoal(for: Date()) == nil)
        #expect(Array(manager.weeklyGoals.values) == [0])
        #expect(UserDefaults.standard.object(forKey: "defaultWeeklyGoal_" + namespace) as? Double == 0)
        #expect(makeManager().defaultWeeklyGoal == nil)
    }

    @Test func reloadClearsADefaultGoalRemovedOnAnotherDevice() {
        let manager = managerWithLongstandingDefault(40)
        UserDefaults.standard.set(0.0, forKey: "defaultWeeklyGoal_" + namespace)
        manager.reload()
        #expect(manager.defaultWeeklyGoal == nil)
    }
}
