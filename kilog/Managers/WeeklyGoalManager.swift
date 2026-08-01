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
    
    private let userDefaultsKey = "weeklyGoals"
    private let completedWeeksKey = "completedWeeks"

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

    init() {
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
            guard let goal = weeklyGoals[key] else { continue }
            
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
            // Only count weeks that had a goal set
            if weeklyGoals[key] != nil {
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
        let goalDates = weeklyGoals.keys.compactMap { formatter.date(from: $0) }
        guard let earliest = goalDates.min(), let latest = goalDates.max() else { return 0 }

        var longest = 0
        var current = 0
        var checkDate = earliest

        while checkDate <= latest {
            let key = formatter.string(from: checkDate)
            if weeklyGoals[key] != nil {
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
    
    private func saveCompletedWeeks() {
        UserDefaults.standard.set(Array(completedWeeks), forKey: completedWeeksKey)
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
    }
    
    private func loadFromUserDefaults() {
        if let dict = UserDefaults.standard.dictionary(forKey: userDefaultsKey) as? [String: Double] {
            weeklyGoals = dict
        }
        if let arr = UserDefaults.standard.stringArray(forKey: completedWeeksKey) {
            completedWeeks = Set(arr)
        }
    }
}
