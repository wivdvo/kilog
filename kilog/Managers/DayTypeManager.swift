//
//  DayTypeManager.swift
//  kilog
//

import Foundation
import Combine

// MARK: - Day Type Enum

enum DayType: String, CaseIterable {
    case normal
    case long
    case workout
    case hike
    
    var displayName: String {
        switch self {
        case .normal: return "Normal Run"
        case .workout: return "Workout"
        case .long: return "Long Run"
        case .hike: return "Hike"
        }
    }
}

// MARK: - Day Type Manager

@MainActor
class DayTypeManager: ObservableObject {
    @Published private(set) var dayTypes: [String: DayType] = [:]
    
    private let userDefaultsKey = "dayTypes"
    
    init() {
        loadFromUserDefaults()
    }
    
    // MARK: Public API
    
    func setDayType(for date: Date, type: DayType) {
        let key = dateKey(for: date)
        dayTypes[key] = type
        saveToUserDefaults()
    }
    
    func getDayType(for date: Date) -> DayType {
        let key = dateKey(for: date)
        return dayTypes[key] ?? .normal
    }
    
    // MARK: Persistence
    
    private func dateKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    
    private func saveToUserDefaults() {
        let dict = dayTypes.mapValues { $0.rawValue }
        UserDefaults.standard.set(dict, forKey: userDefaultsKey)
    }
    
    private func loadFromUserDefaults() {
        guard let dict = UserDefaults.standard.dictionary(forKey: userDefaultsKey) as? [String: String] else {
            return
        }
        dayTypes = dict.compactMapValues { DayType(rawValue: $0) }
    }
}
