//
//  DayTypeManager.swift
//  kilog
//

import Foundation
import Observation

// MARK: - Day Type Enum

enum DayType: String, CaseIterable {
    case normal
    case workout
    case race
    case hike

    var displayName: String {
        switch self {
        case .normal: return "Run"
        case .workout: return "Workout"
        case .race: return "Race"
        case .hike: return "Hike"
        }
    }
}

// MARK: - Day Type Manager

@MainActor
@Observable
class DayTypeManager {
    private(set) var dayTypes: [String: DayType] = [:]
    
    private let userDefaultsKey = "dayTypes"
    
    init() {
        loadFromUserDefaults()
    }
    
    // MARK: Public API
    
    func setDayType(for date: Date, type: DayType) {
        let key = dateKey(for: date)
        if type == .normal {
            dayTypes.removeValue(forKey: key)
        } else {
            dayTypes[key] = type
        }
        saveToUserDefaults()
    }
    
    func getDayType(for date: Date) -> DayType {
        let key = dateKey(for: date)
        return dayTypes[key] ?? .normal
    }
    
    // MARK: Persistence
    
    private static let dateKeyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private func dateKey(for date: Date) -> String {
        Self.dateKeyFormatter.string(from: date)
    }
    
    /// Reload day types from local defaults (after an iCloud sync merge).
    func reload() {
        loadFromUserDefaults()
    }

    private func saveToUserDefaults() {
        let dict = dayTypes.mapValues { $0.rawValue }
        UserDefaults.standard.set(dict, forKey: userDefaultsKey)
        CloudSyncManager.store.set(dict, forKey: userDefaultsKey)
    }

    private func loadFromUserDefaults() {
        guard let dict = UserDefaults.standard.dictionary(forKey: userDefaultsKey) as? [String: String] else {
            return
        }
        dayTypes = dict.compactMapValues { DayType(rawValue: $0) }
        // Migrate any stored .normal entries (normal = absence of type)
        let hadNormals = dayTypes.values.contains(.normal)
        dayTypes = dayTypes.filter { $0.value != .normal }
        if hadNormals {
            saveToUserDefaults()
        }
    }
}
