//
//  WeeklyGoalManager.swift
//  kilog
//

import Foundation
import Observation

// MARK: - Weekly Goal Manager

@MainActor
@Observable
class WeeklyGoalManager {
    private(set) var weeklyGoals: [String: Double] = [:]
    private(set) var completedWeeks: Set<String> = []

    /// Optional fallback goal applied to any week without an explicit goal.
    /// Persisted separately from per-week goals; `nil` means unset.
    var defaultWeeklyGoal: Double? {
        didSet { saveDefaultGoal() }
    }

    /// When true, streaks are assessed against the default weekly goal only,
    /// ignoring per-week explicit goals. When false (default), streaks use the
    /// effective goal (per-week goal, falling back to the default).
    var streakUsesDefaultGoalOnly: Bool = false {
        didSet { saveStreakMode() }
    }

    // Storage keys are namespaced per activity. Running uses the original,
    // unsuffixed keys for backward compatibility; cycling gets its own set so
    // the two activities keep entirely separate goals, streaks and defaults.
    private let userDefaultsKey: String
    private let completedWeeksKey: String
    private let defaultGoalKey: String
    private let streakModeKey: String

    // Cached rather than re-allocated on every key computation — DateFormatter
    // creation is expensive and these run inside streak/render hot paths.
    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static var mondayCalendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        return cal
    }

    init(namespace: String = "") {
        let suffix = namespace.isEmpty ? "" : "_" + namespace
        userDefaultsKey = "weeklyGoals" + suffix
        completedWeeksKey = "completedWeeks" + suffix
        defaultGoalKey = "defaultWeeklyGoal" + suffix
        streakModeKey = "streakUsesDefaultGoalOnly" + suffix
        loadFromUserDefaults()
        cleanupOldGoals()
    }
    
    // MARK: Public API
    
    func setGoal(for date: Date, goal: Double?) {
        let key = weekKey(for: date)
        if let goal = goal, goal > 0 {
            weeklyGoals[key] = goal
        } else {
            weeklyGoals.removeValue(forKey: key)
        }
        saveToUserDefaults()
    }
    
    func getGoal(for date: Date) -> Double? {
        let key = weekKey(for: date)
        return weeklyGoals[key]
    }

    /// The goal that actually applies to a week: an explicit per-week goal if
    /// set, otherwise the default weekly goal. Used for chart markers, streaks
    /// and completion assessment. `getGoal(for:)` stays explicit-only so the
    /// "set a goal" banner keeps prompting even when only a default is set.
    func effectiveGoal(for date: Date) -> Double? {
        if let explicit = getGoal(for: date) {
            return explicit
        }
        if let def = defaultWeeklyGoal, def > 0 {
            return def
        }
        return nil
    }

    /// The goal used to assess streaks for a given week. Normally the effective
    /// goal, but when `streakUsesDefaultGoalOnly` is set, only the default goal
    /// counts — per-week explicit goals are ignored.
    private func streakGoal(for date: Date) -> Double? {
        if streakUsesDefaultGoalOnly {
            if let def = defaultWeeklyGoal, def > 0 {
                return def
            }
            return nil
        }
        return effectiveGoal(for: date)
    }

    func restoreCompletedWeeks(_ weeks: [String]) {
        completedWeeks = Set(weeks)
        saveCompletedWeeks()
    }
    
    // MARK: Streak
    
    /// Assess completed weeks based on actual mileage vs goals.
    /// Call this whenever weekly mileage data updates.
    func assessCompletedWeeks(weeklyMileage: [WeeklyMileage]) {
        // Only assess weeks that have ended (not the current week)
        let now = Date()
        var changed = false
        
        for week in weeklyMileage {
            guard week.weekEndDate <= now else { continue }
            let key = weekKey(for: week.weekStartDate)
            guard let goal = streakGoal(for: week.weekStartDate) else { continue }
            
            let achieved = week.distanceInKm >= goal
            if achieved && !completedWeeks.contains(key) {
                completedWeeks.insert(key)
                changed = true
            } else if !achieved && completedWeeks.contains(key) {
                completedWeeks.remove(key)
                changed = true
            }
        }
        
        if changed {
            saveCompletedWeeks()
        }
    }
    
    /// Current streak: number of consecutive completed weeks ending at the most recent past week.
    var currentStreak: Int {
        let calendar = Self.mondayCalendar
        let formatter = Self.keyFormatter

        guard let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else {
            return 0
        }

        var streak = 0
        // Start from the week before the current week and go backwards
        var checkDate = calendar.date(byAdding: .weekOfYear, value: -1, to: currentWeekStart)!

        while true {
            let key = formatter.string(from: checkDate)
            // Only count weeks that had a goal (explicit or default)
            if streakGoal(for: checkDate) != nil {
                if completedWeeks.contains(key) {
                    streak += 1
                } else {
                    break
                }
            } else {
                // No goal set for this week — skip it (don't break the streak)
                // But stop if we go back more than a year
                if let oneYearAgo = calendar.date(byAdding: .year, value: -1, to: Date()),
                   checkDate < oneYearAgo {
                    break
                }
            }
            checkDate = calendar.date(byAdding: .weekOfYear, value: -1, to: checkDate)!
        }

        return streak
    }

    /// Longest streak ever achieved.
    ///
    /// Walks consecutive calendar weeks from the earliest goal week to the most
    /// recent one, using the same rules as `currentStreak`: a completed goal
    /// week extends the streak, a missed goal week resets it, and a week with no
    /// goal is skipped without breaking the streak. This keeps the two stats
    /// consistent (previously `longestStreak` treated non-adjacent goal weeks as
    /// consecutive, which could disagree with `currentStreak`).
    var longestStreak: Int {
        let calendar = Self.mondayCalendar
        let formatter = Self.keyFormatter

        // Earliest and latest weeks that ever had a goal, as week-start dates.
        // Include assessed (completed) weeks so a default-only goal — which has
        // no entry in `weeklyGoals` — still contributes to the range.
        let goalKeys = Set(weeklyGoals.keys).union(completedWeeks)
        let goalDates = goalKeys.compactMap { formatter.date(from: $0) }
        guard let earliest = goalDates.min(), let latest = goalDates.max() else { return 0 }

        var longest = 0
        var current = 0
        var checkDate = earliest

        while checkDate <= latest {
            let key = formatter.string(from: checkDate)
            if streakGoal(for: checkDate) != nil {
                if completedWeeks.contains(key) {
                    current += 1
                    longest = max(longest, current)
                } else {
                    current = 0
                }
            }
            // Weeks without a goal are skipped without breaking the streak.
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: checkDate) else { break }
            checkDate = next
        }

        return longest
    }
    
    /// Reload goals from local defaults (after an iCloud sync merge).
    func reload() {
        loadFromUserDefaults()
    }

    private func saveCompletedWeeks() {
        let weeks = Array(completedWeeks)
        UserDefaults.standard.set(weeks, forKey: completedWeeksKey)
        CloudSyncManager.store.set(weeks, forKey: completedWeeksKey)
    }
    
    // MARK: Cleanup

    private func cleanupOldGoals() {
        let formatter = Self.keyFormatter
        guard let cutoff = Calendar.current.date(byAdding: .weekOfYear, value: -16, to: Date()) else { return }
        let before = weeklyGoals.count
        weeklyGoals = weeklyGoals.filter { key, _ in
            guard let date = formatter.date(from: key) else { return false }
            return date >= cutoff
        }
        if weeklyGoals.count != before {
            saveToUserDefaults()
        }
    }

    // MARK: Persistence
    
    private func weekKey(for date: Date) -> String {
        guard let weekStart = Self.mondayCalendar.dateInterval(of: .weekOfYear, for: date)?.start else {
            return ""
        }
        return Self.keyFormatter.string(from: weekStart)
    }
    
    private func saveToUserDefaults() {
        UserDefaults.standard.set(weeklyGoals, forKey: userDefaultsKey)
        CloudSyncManager.store.set(weeklyGoals, forKey: userDefaultsKey)
    }

    private func saveDefaultGoal() {
        if let goal = defaultWeeklyGoal, goal > 0 {
            UserDefaults.standard.set(goal, forKey: defaultGoalKey)
            CloudSyncManager.store.set(goal, forKey: defaultGoalKey)
        } else {
            UserDefaults.standard.removeObject(forKey: defaultGoalKey)
            CloudSyncManager.store.removeObject(forKey: defaultGoalKey)
        }
    }

    private func saveStreakMode() {
        UserDefaults.standard.set(streakUsesDefaultGoalOnly, forKey: streakModeKey)
        CloudSyncManager.store.set(streakUsesDefaultGoalOnly, forKey: streakModeKey)
    }

    private func loadFromUserDefaults() {
        if let dict = UserDefaults.standard.dictionary(forKey: userDefaultsKey) as? [String: Double] {
            weeklyGoals = dict
        }
        if let arr = UserDefaults.standard.stringArray(forKey: completedWeeksKey) {
            completedWeeks = Set(arr)
        }
        if UserDefaults.standard.object(forKey: defaultGoalKey) != nil {
            let goal = UserDefaults.standard.double(forKey: defaultGoalKey)
            if goal > 0 { defaultWeeklyGoal = goal }
        }
        if UserDefaults.standard.object(forKey: streakModeKey) != nil {
            streakUsesDefaultGoalOnly = UserDefaults.standard.bool(forKey: streakModeKey)
        }
    }
}
