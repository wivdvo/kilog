//
//  RaceResult.swift
//  kilog
//

import Foundation
import HealthKit

/// What the user picked as a race's result, in place of the automatic run.
enum RaceResultChoice: Codable, Equatable {
    case run(UUID)
    case official(seconds: Int)
    case noResult
}

struct RaceResult: Equatable {
    let seconds: Int
    let pace: Double?
    // The distance the watch recorded. Nil for an official time.
    let runKm: Double?
    // False when the run is much shorter or longer than the race, such as a race
    // that was not finished. Its time says nothing about the target.
    let coversRace: Bool
}

/// How a result compares with the target time.
struct TargetComparison: Equatable {
    let text: String
    let isMet: Bool

    init(text: String, isMet: Bool) {
        self.text = text
        self.isMet = isMet
    }

    init(seconds: Int, target: Int) {
        let difference = PaceCalculator.format(Double(abs(target - seconds)))
        self.init(
            text: seconds == target ? "On target" : difference + (seconds < target ? " under target" : " over target"),
            isMet: seconds <= target
        )
    }
}

// MARK: - Finding the Result

extension Race {
    /// Seconds per km needed to reach the target.
    var targetPace: Double? {
        guard let distanceKm, let targetSeconds else { return nil }
        return Double(targetSeconds) / distanceKm
    }

    /// The runs that started on race day, in order.
    func runs(in workouts: [WorkoutSummary]) -> [WorkoutSummary] {
        guard let day = Calendar.current.dateInterval(of: .day, for: date) else { return [] }
        return workouts
            .filter { $0.type == .running && $0.start >= day.start && $0.start < day.end }
            .sorted { $0.start < $1.start }
    }

    /// The run that was most likely the race: the one nearest to the race
    /// distance, since a warm-up or cool-down can be recorded on its own. Watches
    /// rarely measure the exact distance, but a run more than 10 % off is another
    /// run. Without a race distance it's the longest.
    func automaticRun(in runs: [WorkoutSummary]) -> WorkoutSummary? {
        guard let distanceKm else {
            return runs.filter { $0.distanceKm > 0 }.max { $0.distanceKm < $1.distanceKm }
        }
        return runs
            .filter { matchesDistance($0.distanceKm) }
            .min { abs($0.distanceKm - distanceKm) < abs($1.distanceKm - distanceKm) }
    }

    private func matchesDistance(_ km: Double) -> Bool {
        guard let distanceKm else { return true }
        return abs(km - distanceKm) <= 0.1 * distanceKm
    }

    /// The choice in effect: the user's, or the automatic run if there is none
    /// or the chosen run isn't among this day's runs anymore.
    func effectiveChoice(_ choice: RaceResultChoice?, runs: [WorkoutSummary]) -> RaceResultChoice? {
        switch choice {
        case .official, .noResult:
            return choice
        case .run(let id) where runs.contains { $0.id == id }:
            return choice
        case .run, nil:
            return automaticRun(in: runs).map { .run($0.id) }
        }
    }

    /// The pace is measured over the race distance, not the recorded one, unless
    /// the user picked a run of another length.
    func result(choice: RaceResultChoice?, runs: [WorkoutSummary]) -> RaceResult? {
        switch effectiveChoice(choice, runs: runs) {
        case .run(let id):
            guard let run = runs.first(where: { $0.id == id }) else { return nil }
            let coversRace = matchesDistance(run.distanceKm)
            let km = coversRace ? distanceKm ?? run.distanceKm : run.distanceKm
            return RaceResult(seconds: Int(run.duration.rounded()), pace: km > 0 ? run.duration / km : nil,
                              runKm: run.distanceKm, coversRace: coversRace)
        case .official(let seconds):
            return RaceResult(seconds: seconds, pace: distanceKm.map { Double(seconds) / $0 },
                              runKm: nil, coversRace: true)
        case .noResult, nil:
            return nil
        }
    }
}

// MARK: - Time Input

/// The text of the hours, minutes and seconds fields.
struct TimeInput: Equatable {
    var hours = ""
    var minutes = ""
    var seconds = ""

    init(hours: String = "", minutes: String = "", seconds: String = "") {
        self.hours = hours
        self.minutes = minutes
        self.seconds = seconds
    }

    init(seconds total: Int?) {
        guard let total, total > 0 else { return }
        if total >= 3600 { hours = "\(total / 3600)" }
        minutes = String(format: hours.isEmpty ? "%d" : "%02d", (total % 3600) / 60)
        seconds = String(format: "%02d", total % 60)
    }

    /// Nil while the fields are empty or 0.
    var total: Int? {
        let total = Int(PaceCalculator.seconds(hours: hours, minutes: minutes, seconds: seconds))
        return total > 0 ? total : nil
    }
}
