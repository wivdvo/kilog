//
//  TrainingPlan.swift
//  kilog
//

import Foundation
import HealthKit

// MARK: - Planned Session

/// What is planned for one day. Everything is optional: a session can be only a
/// note, or only a distance.
struct PlannedSession: Equatable {
    var distanceKm: Double?
    // Seconds per km.
    var pace: Int?
    var note = ""
    /// Strength training: a name on the note's first line, the exercises below it.
    /// Made with `gym(_:)`, so it has no distance or pace.
    private(set) var isGym = false

    init(distanceKm: Double? = nil, pace: Int? = nil, note: String = "") {
        self.distanceKm = distanceKm
        self.pace = pace
        self.note = note
    }

    /// The note is never empty, because the kilog MCP server and older versions of
    /// the app know only the note and would take the day for a free one.
    static func gym(_ note: String) -> PlannedSession {
        var session = PlannedSession(note: note.isEmpty ? "Gym" : note)
        session.isGym = true
        return session
    }

    var isEmpty: Bool { !hasTarget && note.isEmpty }

    /// The note's first line, such as "Gym A", and the rest.
    var noteParts: (title: String, details: String) {
        let parts = note.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        return (parts.first.map(String.init) ?? "",
                parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : "")
    }

    /// Whether a run can be compared with it. A note alone is never checked.
    var hasTarget: Bool { distanceKm != nil || pace != nil }

    /// "10 km at 5:15", "10 km", "5:15 per km", or nil without either.
    var targetText: String? {
        switch (distanceKm, pace) {
        case let (km?, pace?): Self.text(km: km) + " km at " + PaceCalculator.format(Double(pace))
        case let (km?, nil): Self.text(km: km) + " km"
        case let (nil, pace?): PaceCalculator.format(Double(pace)) + " per km"
        case (nil, nil): nil
        }
    }

    /// One decimal, left out for whole kilometers.
    static func text(km: Double) -> String {
        let rounded = (km * 10).rounded() / 10
        return String(format: rounded == rounded.rounded() ? "%.0f" : "%.1f", rounded)
    }
}

// MARK: - Matching

/// A run, or several runs of a day taken together, compared with a session.
struct SessionMatch: Equatable {
    let distanceKm: Double
    let pace: Double?
    let fits: Bool

    var text: String {
        PlannedSession.text(km: distanceKm) + " km" + (pace.map { " at " + PaceCalculator.format($0) } ?? "")
    }
}

extension PlannedSession {
    /// How far a run may be off: 15 % of the distance but at least 1 km, and 20
    /// seconds per km. Further off, the user decides whether it counts.
    private static func distanceMargin(_ km: Double) -> Double { max(1, 0.15 * km) }
    private static let paceMargin = 20.0

    /// The run nearest to this session, or all of them together if that is nearer,
    /// since a warm-up and a cool-down can be recorded on their own.
    func match(in runs: [WorkoutSummary]) -> SessionMatch? {
        guard hasTarget else { return nil }
        var candidates = runs.filter { $0.distanceKm > 0 }.map { (km: $0.distanceKm, duration: $0.duration) }
        if candidates.count > 1 {
            candidates.append((candidates.reduce(0) { $0 + $1.km }, candidates.reduce(0) { $0 + $1.duration }))
        }
        guard let best = candidates.min(by: { deviation($0) < deviation($1) }) else { return nil }
        return SessionMatch(distanceKm: best.km, pace: best.duration > 0 ? best.duration / best.km : nil,
                            // Allows for rounding, so that exactly 1 km off still fits.
                            fits: deviation(best) <= 1.000_001)
    }

    /// 1 is right at the margin. The distance or pace that is further off decides.
    private func deviation(_ run: (km: Double, duration: TimeInterval)) -> Double {
        let distance = distanceKm.map { abs(run.km - $0) / Self.distanceMargin($0) } ?? 0
        let pace = pace.map { abs(run.duration / run.km - Double($0)) / Self.paceMargin } ?? 0
        return max(distance, pace)
    }
}

/// The user's answer to whether a session's goal was reached.
struct SessionAnswer: Codable, Equatable {
    // What the answer was about. It no longer applies when the session or the run
    // changes, for example because a second run of the day comes in.
    let sessionKm: Double?
    let sessionPace: Int?
    let runKm: Double
    /// The day of the run, as a `TrainingPlan.key`, if it isn't the session's own.
    let otherDay: String?
    let reached: Bool

    init(session: PlannedSession, run: SessionMatch, otherDay: String? = nil, reached: Bool) {
        sessionKm = session.distanceKm
        sessionPace = session.pace
        runKm = run.distanceKm
        self.otherDay = otherDay
        self.reached = reached
    }

    func applies(to session: PlannedSession, run: SessionMatch, otherDay: String? = nil) -> Bool {
        sessionKm == session.distanceKm && sessionPace == session.pace
            && abs(runKm - run.distanceKm) < 0.05 && self.otherDay == otherDay
    }
}

// MARK: - Training Plan

/// The plan next to what was run: the state of every day and the totals of every
/// week. Days are identified by their start.
struct TrainingPlan {
    enum DayStatus: Equatable {
        case free
        /// Before the loaded weeks, or while they haven't loaded.
        case unknown
        case note
        /// Never missed: without a strength workout in Health it may still have been done.
        case gym(done: Bool)
        case planned
        case missed
        /// `on` is the day of the run, if it isn't the session's own.
        case reached(SessionMatch, on: Date?)
        case notReached(SessionMatch)
        /// Far off, or on the day before or after the session.
        case needsAnswer(SessionMatch, on: Date?)
        case unplannedRun
        case race(Race)
    }

    struct WeekTotals: Equatable {
        let distance: Double
        /// What is still planned for today and later.
        let planned: Double
        let goal: Double?

        var total: Double { distance + planned }

        /// Compared as shown, so that "45 of 45 km" is never short of the goal.
        var missing: Double { goal.map { (($0 - total) * 10).rounded() / 10 } ?? 0 }
        var reachesGoal: Bool { goal != nil && missing <= 0 }
    }

    let today: Date
    var sessions: [Date: PlannedSession] = [:]
    var answers: [Date: [SessionAnswer]] = [:]
    var races: [Date: Race] = [:]
    var runs: [Date: [WorkoutSummary]] = [:]
    /// Per day, with the hikes and walks that count toward the week.
    var distances: [Date: Double] = [:]
    /// Days with a strength workout in Health, or marked as done by the user.
    var gymDays: Set<Date> = []
    /// The first day with loaded runs. Nil until they have loaded.
    var loadedFrom: Date?

    /// Weeks start on Monday, as everywhere in the app.
    static var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    /// The day in saved data, such as "2027-01-14", the same in every time zone.
    static func key(for day: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func day(for key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            .map { calendar.startOfDay(for: $0) }
    }

    // MARK: Days

    func status(of day: Date) -> DayStatus {
        if let race = races[day] { return .race(race) }
        if sessions[day]?.isGym == true { return .gym(done: gymDays.contains(day)) }
        guard isKnown(day) || day >= today else { return .unknown }
        let distance = distances[day] ?? 0

        guard let session = sessions[day], session.hasTarget else {
            if distance > 0 { return .unplannedRun }
            return sessions[day] == nil ? .free : .note
        }
        if let run = session.match(in: runs[day] ?? []) {
            if let answer = answers[day]?.first(where: { $0.applies(to: session, run: run) }) {
                return answer.reached ? .reached(run, on: nil) : .notReached(run)
            }
            return run.fits ? .reached(run, on: nil) : .needsAnswer(run, on: nil)
        }
        for other in neighbors(of: day) {
            guard let run = runOnOtherDay(other, for: session) else { continue }
            let key = Self.key(for: other)
            guard let answer = answers[day]?.first(where: { $0.applies(to: session, run: run, otherDay: key) }) else {
                if isClaimed(other, except: day) { continue }
                return .needsAnswer(run, on: other)
            }
            if answer.reached { return .reached(run, on: other) }
        }
        return day < today ? .missed : .planned
    }

    /// Runs are loaded up to today.
    private func isKnown(_ day: Date) -> Bool {
        guard let loadedFrom else { return false }
        return day >= loadedFrom && day <= today
    }

    private func neighbors(of day: Date) -> [Date] {
        [-1, 1].compactMap { Self.calendar.date(byAdding: .day, value: $0, to: day) }
    }

    /// A run that could be this session, done a day early or late. Only runs that
    /// fit and that have no plan of their own.
    private func runOnOtherDay(_ day: Date, for session: PlannedSession) -> SessionMatch? {
        guard isKnown(day), races[day] == nil, sessions[day]?.hasTarget != true,
              let run = session.match(in: runs[day] ?? []), run.fits else { return nil }
        return run
    }

    /// Whether the user already said that this day's run was another day's session.
    private func isClaimed(_ day: Date, except session: Date) -> Bool {
        neighbors(of: day).contains { other in
            guard other != session, let planned = sessions[other],
                  let run = runOnOtherDay(day, for: planned) else { return false }
            return answers[other]?.contains {
                $0.reached && $0.applies(to: planned, run: run, otherDay: Self.key(for: day))
            } == true
        }
    }

    /// Whether a session can be moved here.
    func canMoveSession(to day: Date) -> Bool {
        day >= today && status(of: day) == .free
    }

    /// The days that wait for an answer.
    var openQuestions: [Date] {
        sessions.keys.filter { if case .needsAnswer = status(of: $0) { true } else { false } }.sorted()
    }

    // MARK: Weeks

    /// The seven days of the week that contains `day`.
    static func week(of day: Date) -> [Date] {
        guard let monday = calendar.dateInterval(of: .weekOfYear, for: day)?.start else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    /// The weeks that show a month, with the days of other months that complete them.
    static func weeks(ofMonth month: Date) -> [[Date]] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        var weeks: [[Date]] = []
        var week = week(of: interval.start)
        while let monday = week.first, monday < interval.end {
            weeks.append(week)
            guard let next = calendar.date(byAdding: .day, value: 7, to: monday) else { break }
            week = Self.week(of: next)
        }
        return weeks
    }

    func totals(ofWeek days: [Date], goal: Double?) -> WeekTotals {
        WeekTotals(distance: days.reduce(0) { $0 + (distances[$1] ?? 0) },
                   planned: days.reduce(0) { $0 + plannedDistance(on: $1) }, goal: goal)
    }

    /// The distance still to come on a day. Missed sessions no longer count.
    private func plannedDistance(on day: Date) -> Double {
        guard day >= today else { return 0 }
        switch status(of: day) {
        case .race(let race):
            return race.automaticRun(in: runs[day] ?? []) == nil ? race.distanceKm ?? 0 : 0
        case .planned, .needsAnswer(_, on: _?):
            return sessions[day]?.distanceKm ?? 0
        default:
            return 0
        }
    }
}
