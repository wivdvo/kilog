import Foundation
import HealthKit
import Testing
@testable import kilog

@MainActor
struct TrainingPlanTests {
    // Thursday 14 January 2027.
    private let today = TrainingPlan.day(for: "2027-01-14")!

    private func day(_ offset: Int) -> Date {
        TrainingPlan.calendar.date(byAdding: .day, value: offset, to: today)!
    }

    private func run(_ km: Double, pace: Double = 330, day offset: Int = 0, hour: Double = 7) -> WorkoutSummary {
        WorkoutSummary(start: day(offset).addingTimeInterval(hour * 3600), type: .running,
                       distanceKm: km, duration: km * pace)
    }

    private func plan(_ sessions: [Int: PlannedSession], runs: [Int: [WorkoutSummary]] = [:],
                      loadedFrom: Int? = -100) -> TrainingPlan {
        TrainingPlan(
            today: today,
            sessions: Dictionary(uniqueKeysWithValues: sessions.map { (day($0.key), $0.value) }),
            runs: Dictionary(uniqueKeysWithValues: runs.map { (day($0.key), $0.value) }),
            distances: Dictionary(uniqueKeysWithValues: runs.map { (day($0.key), $0.value.reduce(0) { $0 + $1.distanceKm }) }),
            loadedFrom: loadedFrom.map(day)
        )
    }

    // MARK: Matching

    @Test(arguments: [(10.0, 11.5, true), (10, 11.6, false), (10, 8.5, true), (10, 8.4, false),
                      // At least 1 km for short sessions.
                      (4, 3, true), (4, 2.9, false), (4, 5, true)])
    func distanceMayBeOffByFifteenPercentOrOneKilometer(planned: Double, ran: Double, fits: Bool) {
        #expect(PlannedSession(distanceKm: planned).match(in: [run(ran)])?.fits == fits)
    }

    @Test(arguments: [(350.0, true), (351, false), (310, true), (309, false)])
    func paceMayBeOffByTwentySeconds(pace: Double, fits: Bool) {
        #expect(PlannedSession(pace: 330).match(in: [run(25, pace: pace)])?.fits == fits)
        #expect(PlannedSession(distanceKm: 10, pace: 330).match(in: [run(10, pace: pace)])?.fits == fits)
    }

    @Test func aNoteAloneIsNeverCompared() {
        #expect(PlannedSession(note: "Gym").match(in: [run(10)]) == nil)
        #expect(PlannedSession(distanceKm: 10).match(in: []) == nil)
        #expect(PlannedSession(distanceKm: 10).match(in: [run(0)]) == nil)
    }

    @Test func theNearestRunCountsOrAllOfThemTogether() {
        let session = PlannedSession(distanceKm: 10)
        #expect(session.match(in: [run(3), run(9.8), run(2)])?.distanceKm == 9.8)
        let together = session.match(in: [run(2, pace: 400), run(6, pace: 300), run(2, pace: 400)])
        #expect(together?.distanceKm == 10)
        #expect(together?.pace == 340)
        #expect(together?.fits == true)
    }

    // MARK: Days

    @Test func daysWithoutARun() {
        let plan = plan([-2: PlannedSession(distanceKm: 6), -1: PlannedSession(note: "Gym"),
                         0: PlannedSession(distanceKm: 10), 1: PlannedSession(note: "Gym")])
        #expect(plan.status(of: day(-3)) == .free)
        #expect(plan.status(of: day(-2)) == .missed)
        #expect(plan.status(of: day(-1)) == .note)
        #expect(plan.status(of: day(0)) == .planned)
        #expect(plan.status(of: day(1)) == .note)
    }

    @Test func nothingIsMissedBeforeTheRunsHaveLoaded() {
        let sessions = [-10: PlannedSession(distanceKm: 6), -2: PlannedSession(distanceKm: 6), 1: PlannedSession(distanceKm: 6)]
        #expect(plan(sessions, loadedFrom: nil).status(of: day(-2)) == .unknown)
        #expect(plan(sessions, loadedFrom: nil).status(of: day(1)) == .planned)
        #expect(plan(sessions, loadedFrom: -5).status(of: day(-10)) == .unknown)
        #expect(plan(sessions, loadedFrom: -5).status(of: day(-2)) == .missed)
    }

    @Test func aRunThatFitsReachesTheGoalAndOneThatIsFarOffAsks() throws {
        var plan = plan([-2: PlannedSession(distanceKm: 12, pace: 330), -5: PlannedSession(distanceKm: 8)],
                        runs: [-2: [run(8.1, pace: 352)], -5: [run(8.2)], -7: [run(6)]])
        guard case .reached(_, on: nil) = plan.status(of: day(-5)) else { Issue.record("not reached"); return }
        #expect(plan.status(of: day(-7)) == .unplannedRun)
        guard case .needsAnswer(let match, on: nil) = plan.status(of: day(-2)) else { Issue.record("no question"); return }
        #expect(plan.openQuestions == [day(-2)])

        let session = try #require(plan.sessions[day(-2)])
        plan.answers[day(-2)] = [SessionAnswer(session: session, run: match, reached: false)]
        #expect(plan.status(of: day(-2)) == .notReached(match))
        plan.answers[day(-2)] = [SessionAnswer(session: session, run: match, reached: true)]
        #expect(plan.status(of: day(-2)) == .reached(match, on: nil))
        #expect(plan.openQuestions.isEmpty)

        // The cool-down comes in later, so the answer was about something else.
        plan.runs[day(-2)]?.append(run(3.9, pace: 330, day: -2, hour: 9))
        #expect(plan.status(of: day(-2)) != .reached(match, on: nil))
        guard case .reached(let both, on: nil) = plan.status(of: day(-2)) else { Issue.record("not reached"); return }
        #expect(abs(both.distanceKm - 12) < 0.001)
    }

    @Test func aRunThatFitsCanBeMarkedAsNotReached() throws {
        var plan = plan([-1: PlannedSession(distanceKm: 8)], runs: [-1: [run(8)]])
        let session = try #require(plan.sessions[day(-1)])
        let match = try #require(session.match(in: [run(8)]))
        plan.answers[day(-1)] = [SessionAnswer(session: session, run: match, reached: false)]
        #expect(plan.status(of: day(-1)) == .notReached(match))
        plan.sessions[day(-1)]?.distanceKm = 7.5
        guard case .reached = plan.status(of: day(-1)) else { Issue.record("an old answer still counts"); return }
    }

    @Test func aRunOnTheDayBeforeOrAfterAsksOnlyWhenItFitsAndWasNotPlanned() {
        let session = PlannedSession(distanceKm: 8)
        guard case .needsAnswer(_, on: day(-2)) = plan([-3: session], runs: [-2: [run(8.3)]]).status(of: day(-3)) else {
            Issue.record("late run"); return
        }
        guard case .needsAnswer(_, on: day(0)) = plan([1: session], runs: [0: [run(8.3)]]).status(of: day(1)) else {
            Issue.record("early run"); return
        }
        #expect(plan([-3: session], runs: [-2: [run(5)]]).status(of: day(-3)) == .missed)
        #expect(plan([-4: session], runs: [-2: [run(8)]]).status(of: day(-4)) == .missed)
        #expect(plan([-3: session, -2: session], runs: [-2: [run(8)]]).status(of: day(-3)) == .missed)
        // A note is no plan for that run.
        #expect(plan([-3: session, -2: PlannedSession(note: "Rest")], runs: [-2: [run(8)]]).openQuestions == [day(-3)])
    }

    @Test func oneRunIsNotUsedForTwoSessions() throws {
        let session = PlannedSession(distanceKm: 8)
        var plan = plan([-3: session, -1: session], runs: [-2: [run(8)]])
        #expect(plan.openQuestions == [day(-3), day(-1)])
        let match = try #require(session.match(in: [run(8)]))
        plan.answers[day(-3)] = [SessionAnswer(session: session, run: match, otherDay: TrainingPlan.key(for: day(-2)), reached: true)]
        #expect(plan.status(of: day(-3)) == .reached(match, on: day(-2)))
        #expect(plan.status(of: day(-1)) == .missed)
    }

    @Test func gymDaysAreDoneOrNotButNeverMissedOrCounted() {
        let gym = PlannedSession.gym("Gym A\nLeg press 2 x 6\nRow 3 x 10")
        #expect(gym.noteParts.title == "Gym A")
        #expect(gym.noteParts.details == "Leg press 2 x 6\nRow 3 x 10")
        #expect(PlannedSession.gym("").note == "Gym")
        #expect(gym.match(in: [run(10)]) == nil)

        var plan = plan([-3: gym, -2: gym, 1: gym], runs: [-2: [run(5)]])
        plan.gymDays = [day(-2)]
        #expect(plan.status(of: day(-3)) == .gym(done: false))
        #expect(plan.status(of: day(-2)) == .gym(done: true))
        #expect(plan.status(of: day(1)) == .gym(done: false))
        #expect(!plan.canMoveSession(to: day(1)))
        #expect(plan.openQuestions.isEmpty)
        let totals = plan.totals(ofWeek: TrainingPlan.week(of: today), goal: nil)
        #expect(totals.distance == 5)
        #expect(totals.planned == 0)
    }

    @Test func aRunOnAGymDayCanStillBeTheSessionOfTheDayBefore() {
        let plan = plan([-2: PlannedSession(distanceKm: 8), -1: .gym("Gym")], runs: [-1: [run(8)]])
        #expect(plan.openQuestions == [day(-2)])
    }

    @Test func racesComeBeforeSessions() {
        var plan = plan([2: PlannedSession(distanceKm: 5)])
        let race = Race(name: "Half", date: day(2), distanceKm: 21.0975)
        plan.races[day(2)] = race
        #expect(plan.status(of: day(2)) == .race(race))
        #expect(!plan.canMoveSession(to: day(2)))
        #expect(plan.totals(ofWeek: TrainingPlan.week(of: today), goal: nil).planned == 21.0975)
    }

    @Test func sessionsMoveOnlyToFreeDaysFromTodayOn() {
        let plan = plan([1: PlannedSession(note: "Gym")], runs: [-1: [run(8)]])
        #expect(!plan.canMoveSession(to: day(-2)))
        #expect(plan.canMoveSession(to: day(0)))
        #expect(!plan.canMoveSession(to: day(1)))
        #expect(plan.canMoveSession(to: day(2)))
    }

    // MARK: Weeks

    @Test func theWeekFromTheMockup() {
        let plan = plan([-3: PlannedSession(distanceKm: 8, pace: 350), -2: PlannedSession(distanceKm: 12, pace: 330),
                         -1: PlannedSession(distanceKm: 6), 0: PlannedSession(distanceKm: 10, pace: 315),
                         1: PlannedSession(note: "Gym"), 3: PlannedSession(distanceKm: 18)],
                        runs: [-3: [run(8.2, pace: 346)], -2: [run(8.1, pace: 352)]])
        let totals = plan.totals(ofWeek: TrainingPlan.week(of: today), goal: 45)
        #expect(PlannedSession.text(km: totals.distance) == "16.3")
        #expect(totals.planned == 28)
        #expect(PlannedSession.text(km: totals.total) == "44.3")
        #expect(totals.missing == 0.7)
        #expect(!totals.reachesGoal)
        #expect(plan.totals(ofWeek: TrainingPlan.week(of: today), goal: 44.3).reachesGoal)
        #expect(!plan.totals(ofWeek: TrainingPlan.week(of: today), goal: nil).reachesGoal)
    }

    @Test func todaysPlanIsReplacedByTodaysRun() {
        let session = [0: PlannedSession(distanceKm: 10)]
        let week = TrainingPlan.week(of: today)
        #expect(plan(session).totals(ofWeek: week, goal: nil).total == 10)
        #expect(plan(session, runs: [0: [run(9.5)]]).totals(ofWeek: week, goal: nil).total == 9.5)
        // Far off, so the app asks, but the distance is what it is.
        #expect(plan(session, runs: [0: [run(4)]]).totals(ofWeek: week, goal: nil).total == 4)
    }

    @Test func aSessionDoneADayEarlyNoLongerCountsAsPlanned() throws {
        let session = PlannedSession(distanceKm: 8)
        var plan = plan([1: session], runs: [0: [run(8)]])
        let week = TrainingPlan.week(of: today)
        // Until the user answers, both count.
        #expect(plan.totals(ofWeek: week, goal: nil).total == 16)
        let match = try #require(session.match(in: [run(8)]))
        plan.answers[day(1)] = [SessionAnswer(session: session, run: match, otherDay: TrainingPlan.key(for: today), reached: true)]
        #expect(plan.totals(ofWeek: week, goal: nil).total == 8)
        plan.answers[day(1)] = [SessionAnswer(session: session, run: match, otherDay: TrainingPlan.key(for: today), reached: false)]
        #expect(plan.status(of: day(1)) == .planned)
        #expect(plan.totals(ofWeek: week, goal: nil).total == 16)
    }

    @Test func monthsShowWholeWeeksFromMonday() {
        let january = TrainingPlan.weeks(ofMonth: today)
        #expect(january.count == 5)
        #expect(january.allSatisfy { $0.count == 7 })
        #expect(january.first?.first.map(TrainingPlan.key(for:)) == "2026-12-28")
        #expect(january.last?.last.map(TrainingPlan.key(for:)) == "2027-01-31")
        #expect(TrainingPlan.weeks(ofMonth: TrainingPlan.day(for: "2027-02-10")!).count == 4)
        #expect(TrainingPlan.weeks(ofMonth: TrainingPlan.day(for: "2027-05-10")!).count == 6)
    }

    // MARK: Text

    @Test func targetsLeaveOutWhatIsNotPlanned() {
        #expect(PlannedSession(distanceKm: 10, pace: 315).targetText == "10 km at 5:15")
        #expect(PlannedSession(distanceKm: 7.5).targetText == "7.5 km")
        #expect(PlannedSession(pace: 300).targetText == "5:00 per km")
        #expect(PlannedSession(note: "Gym").targetText == nil)
        #expect(PlannedSession().isEmpty)
        #expect(!PlannedSession(note: "Gym").isEmpty)
    }
}

// MARK: - Storage

@MainActor
final class TrainingPlanManagerTests {
    // Every test gets its own storage keys, so a real plan is never touched.
    private let namespace = "test-" + UUID().uuidString
    private let monday = TrainingPlan.day(for: "2027-01-11")!
    private let tuesday = TrainingPlan.day(for: "2027-01-12")!

    deinit {
        for key in ["plannedSessions_v1_", "sessionAnswers_v1_", "gymDays_v1_"].map({ $0 + namespace }) {
            UserDefaults.standard.removeObject(forKey: key)
            NSUbiquitousKeyValueStore.default.removeObject(forKey: key)
        }
    }

    private func manager() -> TrainingPlanManager { TrainingPlanManager(namespace: namespace) }

    @Test func sessionsAreSavedWithOnlyWhatWasFilledIn() {
        let first = manager()
        first.setSession(PlannedSession(distanceKm: 10, pace: 315, note: "3 × 2 km"), on: monday)
        first.setSession(PlannedSession(note: "Gym"), on: tuesday)
        let second = manager()
        #expect(second.sessions == [monday: PlannedSession(distanceKm: 10, pace: 315, note: "3 × 2 km"),
                                    tuesday: PlannedSession(note: "Gym")])
        second.setSession(PlannedSession(), on: tuesday)
        #expect(manager().sessions.keys.sorted() == [monday])
    }

    /// Older versions of the app and the kilog MCP server read the note.
    @Test func gymSessionsAreSavedAsANoteWithAType() throws {
        let key = "plannedSessions_v1_" + namespace
        let first = manager()
        first.setSession(.gym("Gym A\nRow 3 x 10"), on: monday)
        first.setSession(.gym(""), on: tuesday)
        let stored = try #require(UserDefaults.standard.dictionary(forKey: key) as? [String: [String: String]])
        #expect(stored == ["2027-01-11": ["type": "gym", "note": "Gym A\nRow 3 x 10"],
                           "2027-01-12": ["type": "gym", "note": "Gym"]])
        #expect(manager().sessions == first.sessions)

        // Days from before there were types, or with one from a newer version, stay as they are.
        UserDefaults.standard.set(["2027-01-11": ["note": "Gym A"], "2027-01-12": ["type": "bike", "note": "Easy"]], forKey: key)
        #expect(manager().sessions == [monday: PlannedSession(note: "Gym A"), tuesday: PlannedSession(note: "Easy")])
    }

    @Test func markedGymDaysAreSavedOnlyOnThisDevice() {
        let first = manager()
        first.markGym(true, on: monday)
        first.markGym(true, on: tuesday)
        first.markGym(false, on: monday)
        #expect(manager().markedGymDays == [tuesday])
        #expect(NSUbiquitousKeyValueStore.default.object(forKey: "gymDays_v1_" + namespace) == nil)
    }

    @Test(arguments: [false, true])
    func strengthWorkoutsCheckOffTheGymWithoutAddingDistance(fails: Bool) async {
        let start = Calendar.current.startOfDay(for: Date())
        func workout(_ type: HKWorkoutActivityType, km: Double) -> HKWorkout {
            HKWorkout(activityType: type, start: start, end: start.addingTimeInterval(60), duration: 60,
                      totalEnergyBurned: nil, totalDistance: HKQuantity(unit: .meter(), doubleValue: km * 1000), metadata: nil)
        }
        let runs = [workout(.running, km: 8)], strength = [workout(.traditionalStrengthTraining, km: 1)]
        var queries = 0
        let health = HealthKitManager(healthAvailable: { true }, authorizationStatus: { .unnecessary },
                                      queryWorkouts: { _, _, _ in
            queries += 1
            if queries == 1 { return runs }
            if fails { throw CocoaError(.featureUnsupported) }
            return strength
        })
        health.includeCycling = false
        await health.activate()
        let manager = manager()
        manager.setSession(.gym("Gym A"), on: start)
        let plan = manager.plan(healthKitManager: health, raceManager: RaceManager())
        #expect(health.hasLoadedOnce)
        #expect(plan.distances[start] == 8)
        #expect(health.weeklyMileage.last?.distanceInKm == 8)
        #expect(plan.gymDays == (fails ? [] : [start]))
    }

    /// Syncing combines the days of all devices, so a removed day has to stay in the data.
    @Test func removedSessionsStayInTheDataAsEmpty() throws {
        let manager = manager()
        manager.setSession(PlannedSession(distanceKm: 10), on: monday)
        manager.setSession(nil, on: monday)
        manager.setSession(PlannedSession(distanceKm: 5), on: tuesday)
        let wednesday = TrainingPlan.day(for: "2027-01-13")!
        manager.moveSession(from: tuesday, to: wednesday)
        let stored = try #require(UserDefaults.standard.dictionary(forKey: "plannedSessions_v1_" + namespace) as? [String: [String: Any]])
        #expect(stored.keys.sorted() == ["2027-01-11", "2027-01-12", "2027-01-13"])
        #expect(stored["2027-01-11"]?.isEmpty == true)
        #expect(stored["2027-01-12"]?.isEmpty == true)
        #expect(self.manager().sessions == [wednesday: PlannedSession(distanceKm: 5)])
    }

    @Test func answersAreSavedOnlyOnThisDevice() throws {
        let first = manager()
        let session = PlannedSession(distanceKm: 12)
        first.setSession(session, on: monday)
        let run = SessionMatch(distanceKm: 8, pace: 330, fits: false)
        first.answer(false, for: run, on: nil, sessionOn: monday)
        first.answer(true, for: run, on: nil, sessionOn: monday)
        first.answer(false, for: run, on: tuesday, sessionOn: monday)
        #expect(manager().answers[monday] == [
            SessionAnswer(session: session, run: run, reached: true),
            SessionAnswer(session: session, run: run, otherDay: "2027-01-12", reached: false)
        ])
        #expect(NSUbiquitousKeyValueStore.default.object(forKey: "sessionAnswers_v1_" + namespace) == nil)
    }

    @Test func answersGoWhenTheTargetChangesButNotWithTheNote() {
        let manager = manager()
        manager.setSession(PlannedSession(distanceKm: 12), on: monday)
        manager.answer(false, for: SessionMatch(distanceKm: 8, pace: 330, fits: false), on: nil, sessionOn: monday)
        manager.setSession(PlannedSession(distanceKm: 12, note: "Hot"), on: monday)
        #expect(manager.answers[monday]?.count == 1)
        manager.setSession(PlannedSession(distanceKm: 10, note: "Hot"), on: monday)
        #expect(manager.answers.isEmpty)
        #expect(self.manager().answers.isEmpty)
    }

    @Test func thePlanUsesRunsForMatchingAndAllDistanceForTheWeek() async {
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        func workout(_ type: HKWorkoutActivityType, km: Double) -> HKWorkout {
            HKWorkout(activityType: type, start: start, end: start.addingTimeInterval(60), duration: km * 330,
                      totalEnergyBurned: nil, totalDistance: HKQuantity(unit: .meter(), doubleValue: km * 1000), metadata: nil)
        }
        let samples = [workout(.running, km: 8), workout(.hiking, km: 5)]
        let health = HealthKitManager(healthAvailable: { true }, authorizationStatus: { .unnecessary },
                                      queryWorkouts: { _, _, _ in samples })
        health.includeCycling = false
        let manager = manager()
        #expect(manager.plan(healthKitManager: health, raceManager: RaceManager(), now: now).loadedFrom == nil)
        await health.activate()
        let plan = manager.plan(healthKitManager: health, raceManager: RaceManager(), now: now)
        #expect(plan.today == start)
        #expect(plan.loadedFrom == health.windowStart)
        #expect(plan.runs[start]?.map(\.distanceKm) == [8])
        #expect(plan.distances[start] == 13)
    }
}
