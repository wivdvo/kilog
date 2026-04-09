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
    
    private let userDefaultsKey = "weeklyGoals"
    
    init() {
        loadFromUserDefaults()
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
        guard let dict = UserDefaults.standard.dictionary(forKey: userDefaultsKey) as? [String: Double] else {
            return
        }
        weeklyGoals = dict
    }
}
