//
//  DemoHealthData.swift
//  kilog
//
//  DEBUG only. Launch with `-demoHealthData` to run against generated
//  workouts, since the Simulator's Health store is empty.
//

#if DEBUG
import Foundation
import HealthKit

enum DemoHealthData {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("-demoHealthData")
    }

    static func healthKitManager() -> HealthKitManager {
        HealthKitManager(
            healthAvailable: { true },
            authorizationStatus: { .unnecessary },
            authorize: {},
            queryWorkouts: { try await query($0, $1, $2) }
        )
    }

    private static var heartRateGranted = false

    static func historyStore() -> HistoryStore {
        HistoryStore(
            queryWorkouts: { try await query($0, $1, $2) },
            averageHeartRate: { workout, _ in
                // Heart rate only for the last ~18 months, like a newer watch.
                guard workout.start > Date().addingTimeInterval(-540 * 86_400), workout.distanceKm > 0 else {
                    return nil
                }
                let secondsPerKm = workout.duration / workout.distanceKm
                return 150 + (330 - secondsPerKm) / 6 + workout.start.timeIntervalSince1970.truncatingRemainder(dividingBy: 7)
            },
            heartRateAuthorizationStatus: { heartRateGranted ? .unnecessary : .shouldRequest },
            requestHeartRateAuthorization: { heartRateGranted = true }
        )
    }

    private static func query(_ predicate: NSPredicate, _ start: Date, _ end: Date) async throws -> [HKWorkout] {
        // `-demoQueryDelay <seconds>` slows queries down to test interrupted loads.
        let delay = UserDefaults.standard.double(forKey: "demoQueryDelay")
        try await Task.sleep(for: .seconds(delay > 0 ? delay : 0.3))
        // HealthKit predicates can't be evaluated in-process, so read the
        // activity types out of the predicate's text instead.
        let format = predicate.predicateFormat
        let matches = workouts.filter {
            $0.startDate < end && $0.endDate > start
                && format.range(of: "\\b\($0.workoutActivityType.rawValue)\\b", options: .regularExpression) != nil
        }
        print("[demo] workout query \(start.formatted()) – \(end.formatted()): \(matches.count) workouts")
        return matches
    }

    // About six years of runs getting gradually faster, with a quiet year
    // (like real data), occasional hikes, and rides in the last 18 months.
    private static let workouts: [HKWorkout] = {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var random = SeededGenerator(seed: 42)
        var result: [HKWorkout] = []
        var day = calendar.date(byAdding: .year, value: -6, to: today)!
        while day <= today {
            let yearsAgo = today.timeIntervalSince(day) / (365 * 86_400)
            let quiet = yearsAgo > 3.3 && yearsAgo < 4.3
            let isSunday = calendar.component(.weekday, from: day) == 1
            if Double.random(in: 0..<1, using: &random) < (quiet ? 0.01 : 0.5) {
                let km = isSunday ? Double.random(in: 14...24, using: &random) : Double.random(in: 5...11, using: &random)
                let fitness = 1 - min(yearsAgo, 6) / 20
                let secondsPerKm = (isSunday ? 345.0 : 320.0) / fitness + Double.random(in: -15...25, using: &random)
                result.append(workout(.running, day: day, hour: 7, km: km, secondsPerKm: secondsPerKm))
            }
            if !quiet, Double.random(in: 0..<1, using: &random) < 0.03 {
                let km = Double.random(in: 8...18, using: &random)
                result.append(workout(.hiking, day: day, hour: 10, km: km, secondsPerKm: 720))
            }
            if yearsAgo < 1.5, calendar.component(.weekday, from: day) == 7,
               Double.random(in: 0..<1, using: &random) < 0.6 {
                let km = Double.random(in: 30...80, using: &random)
                let secondsPerKm = Double.random(in: 115...150, using: &random)
                result.append(workout(.cycling, day: day, hour: 9, km: km, secondsPerKm: secondsPerKm))
            }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return result
    }()

    private static func workout(_ type: HKWorkoutActivityType, day: Date, hour: Int,
                                km: Double, secondsPerKm: Double) -> HKWorkout {
        let start = day.addingTimeInterval(Double(hour) * 3600)
        let duration = km * secondsPerKm
        return HKWorkout(activityType: type, start: start, end: start.addingTimeInterval(duration),
                         duration: duration, totalEnergyBurned: nil,
                         totalDistance: HKQuantity(unit: .meter(), doubleValue: km * 1000), metadata: nil)
    }
}

// SplitMix64, so the demo data is the same on every launch.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
#endif
