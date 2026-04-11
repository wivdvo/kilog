//
//  WeeklyGoalManager.swift
//  kilog
//

import Foundation
import Combine

// MARK: - Weekly Goal Manager

@MainActor
class WeeklyGoalManager: ObservableObject {
    @Published private(set) var weeklyGoals: [String: Double] = [:]
    @Published private(set) var completedWeeks: Set<String> = []
    
    private let userDefaultsKey = "weeklyGoals"
    private let completedWeeksKey = "completedWeeks"
    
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
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        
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
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        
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
    var longestStreak: Int {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        
        // Get all week keys that had goals, sorted chronologically
        let sortedGoalWeeks = weeklyGoals.keys.sorted()
        guard !sortedGoalWeeks.isEmpty else { return 0 }
        
        var longest = 0
        var current = 0
        
        for key in sortedGoalWeeks {
            if completedWeeks.contains(key) {
                current += 1
                longest = max(longest, current)
            } else {
                current = 0
            }
        }
        
        return longest
    }
    
    private func saveCompletedWeeks() {
        UserDefaults.standard.set(Array(completedWeeks), forKey: completedWeeksKey)
    }
    
    // MARK: Cleanup

    private func cleanupOldGoals() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let oneYearAgo = Calendar.current.date(byAdding: .year, value: -1, to: Date()) else { return }
        let before = weeklyGoals.count
        weeklyGoals = weeklyGoals.filter { key, _ in
            guard let date = formatter.date(from: key) else { return false }
            return date >= oneYearAgo
        }
        if weeklyGoals.count != before {
            saveToUserDefaults()
        }
    }

    // MARK: Persistence
    
    private func weekKey(for date: Date) -> String {
        var calendar = Calendar.current
        calendar.firstWeekday = 2 // Monday
        
        guard let weekStart = calendar.dateInterval(of: .weekOfYear, for: date)?.start else {
            return ""
        }
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: weekStart)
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
