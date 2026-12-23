import Foundation
import HealthKit
import Testing
@testable import kilog

@MainActor
struct RaceResultTests {
    private let day = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 11))!

    private func run(_ km: Double, minutes: Double, hour: Double, type: HKWorkoutActivityType = .running) -> WorkoutSummary {
        WorkoutSummary(start: day.addingTimeInterval(hour * 3600), type: type, distanceKm: km, duration: minutes * 60)
    }

    private func race(km: Double? = nil, target: Int? = nil) -> Race {
        Race(name: "Race", date: day.addingTimeInterval(15 * 3600), distanceKm: km, targetSeconds: target)
    }

    @Test func racesSavedBeforeDistancesExistedStillLoad() throws {
        let json = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Old","date":700000000}]"#
        let races = try JSONDecoder().decode([Race].self, from: Data(json.utf8))
        #expect(races.map(\.name) == ["Old"])
        #expect(races[0].distanceKm == nil)
        #expect(races[0].targetSeconds == nil)
        #expect(races[0].targetPace == nil)
    }

    @Test func targetPaceIsTimeOverDistance() throws {
        let pace = try #require(race(km: 21.0975, target: 6300).targetPace)
        #expect(PaceCalculator.format(pace) == "4:59")
        #expect(race(km: 10).targetPace == nil)
        #expect(race(target: 3000).targetPace == nil)
    }

    @Test func onlyRunsFromRaceDayAreOffered() {
        let morning = run(5, minutes: 25, hour: 0)
        let evening = run(6, minutes: 30, hour: 23)
        let found = race().runs(in: [
            evening, morning, run(7, minutes: 35, hour: -1), run(8, minutes: 40, hour: 24),
            run(21, minutes: 200, hour: 9, type: .hiking)
        ])
        #expect(found == [morning, evening])
    }

    @Test func theRunNearestToTheRaceDistanceIsTheResult() {
        let warmUp = run(2.1, minutes: 12, hour: 9)
        let half = run(21.34, minutes: 104, hour: 10)
        let coolDown = run(1.4, minutes: 9, hour: 12)
        let runs = [warmUp, half, coolDown]
        #expect(race(km: 21.0975).automaticRun(in: runs) == half)
        // A short race after a long warm-up isn't the longest run.
        #expect(race(km: 1.5).automaticRun(in: runs) == coolDown)
        // Without a distance the longest run is the best guess.
        #expect(race().automaticRun(in: runs) == half)
        // Nothing that day is close to a marathon.
        #expect(race(km: 42.195).automaticRun(in: runs) == nil)
        #expect(race().automaticRun(in: []) == nil)
        #expect(race().automaticRun(in: [run(0, minutes: 30, hour: 8)]) == nil)
    }

    @Test func paceUsesTheOfficialDistance() throws {
        let half = run(21.34, minutes: 104.2, hour: 10)
        let result = try #require(race(km: 21.0975).result(choice: nil, runs: [half]))
        #expect(result.seconds == 6252)
        #expect(result.pace.map(PaceCalculator.format) == "4:56")
        let unknown = try #require(race().result(choice: nil, runs: [half]))
        #expect(unknown.runKm == 21.34)
        #expect(unknown.pace.map(PaceCalculator.format) == "4:53")
    }

    @Test func aChoiceReplacesTheAutomaticResult() {
        let half = run(21.34, minutes: 104, hour: 10)
        let warmUp = run(2.1, minutes: 12, hour: 9)
        let race = race(km: 21.0975), runs = [warmUp, half]
        #expect(race.result(choice: .run(warmUp.id), runs: runs)?.seconds == 720)
        #expect(race.result(choice: .official(seconds: 6249), runs: runs)?.seconds == 6249)
        #expect(race.result(choice: .official(seconds: 6249), runs: [])?.seconds == 6249)
        #expect(race.result(choice: .noResult, runs: runs) == nil)
        // The chosen run is gone from Health, or the race moved to another day.
        #expect(race.result(choice: .run(UUID()), runs: runs)?.seconds == 6240)
    }

    @Test func aRunOfAnotherLengthIsNotMeasuredAgainstTheRace() throws {
        let short = run(6, minutes: 33, hour: 9)
        let race = race(km: 42.195, target: 14400)
        let result = try #require(race.result(choice: .run(short.id), runs: [short]))
        #expect(!result.coversRace)
        #expect(result.pace.map { PaceCalculator.format($0) } == "5:30")
        #expect(race.result(choice: .official(seconds: 14300), runs: [short])?.coversRace == true)
        let full = run(42.6, minutes: 238, hour: 9)
        #expect(race.result(choice: nil, runs: [full])?.coversRace == true)
    }

    @Test func comparisonWithTheTarget() {
        #expect(TargetComparison(seconds: 6252, target: 6300) == TargetComparison(text: "0:48 under target", isMet: true))
        #expect(TargetComparison(seconds: 2921, target: 2880) == TargetComparison(text: "0:41 over target", isMet: false))
        #expect(TargetComparison(seconds: 3000, target: 3000) == TargetComparison(text: "On target", isMet: true))
    }

    @Test func choicesSurviveSaving() throws {
        let choices: [UUID: RaceResultChoice] = [
            UUID(): .run(UUID()), UUID(): .official(seconds: 6249), UUID(): .noResult
        ]
        let data = try JSONEncoder().encode(choices)
        #expect(try JSONDecoder().decode([UUID: RaceResultChoice].self, from: data) == choices)
    }

    @Test func pastRacesAreGroupedByYearNewestFirst() {
        func race(_ name: String, _ year: Int, _ month: Int) -> Race {
            Race(name: name, date: Calendar.current.date(from: DateComponents(year: year, month: month, day: 5))!)
        }
        let years = RaceManager.byYear([race("a", 2024, 3), race("b", 2025, 1), race("c", 2025, 12)])
        #expect(years.map(\.year) == [2025, 2024])
        #expect(years.map { $0.races.map(\.name) } == [["c", "b"], ["a"]])
    }

    @Test func timeInputKeepsHoursMinutesAndSeconds() {
        #expect(TimeInput(seconds: 6300) == TimeInput(hours: "1", minutes: "45", seconds: "00"))
        #expect(TimeInput(seconds: 1378) == TimeInput(hours: "", minutes: "22", seconds: "58"))
        #expect(TimeInput(seconds: nil).total == nil)
        #expect(TimeInput(hours: "", minutes: "90", seconds: "").total == 5400)
    }
}
