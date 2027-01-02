//
//  TrainingPlanManager.swift
//  kilog
//

import Foundation
import HealthKit
import Observation

// MARK: - Training Plan Manager

/// Stores the planned sessions and the user's answers about them.
@MainActor
@Observable
final class TrainingPlanManager {
    private(set) var sessions: [Date: PlannedSession] = [:]
    // App Review guideline 5.1.3 forbids health information in iCloud, and an
    // answer says how far the user ran, so these stay on this device.
    private(set) var answers: [Date: [SessionAnswer]] = [:]
    /// Days the user marked as gym, for when Health has no strength workout. On
    /// this device only, as the answers.
    private(set) var markedGymDays: Set<Date> = []

    static let sessionsKey = "plannedSessions_v1"
    private let sessionsKey: String
    private let answersKey: String
    private let gymDaysKey: String

    init(namespace: String = "") {
        let suffix = namespace.isEmpty ? "" : "_" + namespace
        sessionsKey = Self.sessionsKey + suffix
        answersKey = "sessionAnswers_v1" + suffix
        gymDaysKey = "gymDays_v1" + suffix
        load()
    }

    // MARK: Sessions

    /// Nil or an empty session removes the day's plan.
    func setSession(_ session: PlannedSession?, on day: Date) {
        let session = session?.isEmpty == true ? nil : session
        guard sessions[day] != session else { return }
        let targetChanged = sessions[day]?.distanceKm != session?.distanceKm || sessions[day]?.pace != session?.pace
        sessions[day] = session
        save([day])
        if targetChanged, answers.removeValue(forKey: day) != nil { saveAnswers() }
    }

    func moveSession(from day: Date, to newDay: Date) {
        guard day != newDay, let session = sessions[day] else { return }
        sessions[day] = nil
        sessions[newDay] = session
        save([day, newDay])
        if answers.removeValue(forKey: day) != nil { saveAnswers() }
    }

    // MARK: Answers

    /// Keeps one answer for each day the run can be on: "no" to yesterday's run
    /// says nothing about tomorrow's.
    func answer(_ reached: Bool, for run: SessionMatch, on runDay: Date?, sessionOn day: Date) {
        guard let session = sessions[day] else { return }
        let otherDay = runDay.map { TrainingPlan.key(for: $0) }
        answers[day, default: []].removeAll { $0.otherDay == otherDay }
        answers[day, default: []].append(SessionAnswer(session: session, run: run, otherDay: otherDay, reached: reached))
        saveAnswers()
    }

    // MARK: Gym

    func markGym(_ done: Bool, on day: Date) {
        if done { markedGymDays.insert(day) } else { markedGymDays.remove(day) }
        UserDefaults.standard.set(markedGymDays.map { TrainingPlan.key(for: $0) }.sorted(), forKey: gymDaysKey)
    }

    // MARK: Plan

    /// The sessions and answers next to the loaded runs and the races.
    func plan(healthKitManager: HealthKitManager, raceManager: RaceManager, now: Date = Date()) -> TrainingPlan {
        let calendar = Calendar.current
        // Nil when running is turned off: then nothing is known about past sessions.
        let runs = healthKitManager.recentWorkouts[.run]
        return TrainingPlan(
            today: calendar.startOfDay(for: now),
            sessions: sessions,
            answers: answers,
            races: Dictionary(raceManager.races.map { (calendar.startOfDay(for: $0.date), $0) }) { first, _ in first },
            runs: Dictionary(grouping: (runs ?? []).filter { $0.type == .running }) { calendar.startOfDay(for: $0.start) },
            distances: Dictionary(healthKitManager.dailyMileage.map { ($0.date, $0.distanceInKm) }) { first, _ in first },
            gymDays: markedGymDays.union(healthKitManager.strengthDays),
            loadedFrom: runs == nil ? nil : healthKitManager.windowStart
        )
    }

    // MARK: Persistence

    /// Reload sessions from local defaults (after an iCloud sync merge).
    func reload() {
        load()
    }

    /// Sessions are saved as a dictionary per day. A removed one stays as an empty
    /// dictionary, because syncing combines the days of all devices and would
    /// otherwise bring it back.
    private func save(_ days: [Date]) {
        var stored = UserDefaults.standard.dictionary(forKey: sessionsKey) ?? [:]
        for day in days {
            stored[TrainingPlan.key(for: day)] = sessions[day]?.stored ?? [String: Any]()
        }
        UserDefaults.standard.set(stored, forKey: sessionsKey)
        CloudSyncManager.store.set(stored, forKey: sessionsKey)
    }

    private func saveAnswers() {
        let stored = Dictionary(uniqueKeysWithValues: answers.map { (TrainingPlan.key(for: $0.key), $0.value) })
        UserDefaults.standard.set(try? JSONEncoder().encode(stored), forKey: answersKey)
    }

    private func load() {
        sessions = [:]
        for (key, value) in UserDefaults.standard.dictionary(forKey: sessionsKey) ?? [:] {
            guard let day = TrainingPlan.day(for: key), let stored = value as? [String: Any] else { continue }
            let session = PlannedSession(stored: stored)
            if !session.isEmpty { sessions[day] = session }
        }

        answers = [:]
        if let data = UserDefaults.standard.data(forKey: answersKey),
           let stored = try? JSONDecoder().decode([String: [SessionAnswer]].self, from: data) {
            for (key, value) in stored {
                if let day = TrainingPlan.day(for: key) { answers[day] = value }
            }
        }

        markedGymDays = Set((UserDefaults.standard.stringArray(forKey: gymDaysKey) ?? []).compactMap(TrainingPlan.day(for:)))
    }
}

private extension PlannedSession {
    var stored: [String: Any] {
        var stored: [String: Any] = [:]
        stored["km"] = distanceKm
        stored["pace"] = pace
        if !note.isEmpty { stored["note"] = note }
        if isGym { stored["type"] = "gym" }
        return stored
    }

    init(stored: [String: Any]) {
        let note = stored["note"] as? String ?? ""
        // Without a type it is a run or only a note, as in older versions.
        self = stored["type"] as? String == "gym"
            ? .gym(note)
            : PlannedSession(distanceKm: stored["km"] as? Double, pace: stored["pace"] as? Int, note: note)
    }
}
