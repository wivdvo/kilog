//
//  DayTypeManager.swift
//  kilog
//

import Foundation
import Observation

// MARK: - Activity Mode

/// The kind of activity the overview is currently showing. Running and cycling
/// have independent data and day-type assignments.
enum ActivityMode: String, CaseIterable {
    case run
    case bike

    var displayName: String {
        switch self {
        case .run:  return "Run"
        case .bike: return "Bike"
        }
    }
}

// MARK: - Day Type Enum

enum DayType: String, CaseIterable {
    case normal
    case trail
    case workout
    case race
    case hike
    case walk

    var displayName: String {
        switch self {
        case .normal: return "Run"
        case .trail: return "Trail"
        case .workout: return "Workout"
        case .race: return "Race"
        case .hike: return "Hike"
        case .walk: return "Walk"
        }
    }
}

// MARK: - Day Type Manager

@MainActor
@Observable
final class DayTypeManager {
    private(set) var dayTypes: [String: DayType] = [:]
    
    private let userDefaultsKey = "dayTypes"
    
    init() {
        loadFromUserDefaults()
    }
    
    // MARK: Public API
    
    /// Records an explicit user choice for a day. Every choice is persisted,
    /// including `.normal` ("Run"), so a manual pick always overrides
    /// auto-detection (e.g. an auto-flagged hike) and sticks across refreshes.
    /// Choices are kept separately per activity.
    func setDayType(for date: Date, type: DayType, activity: ActivityMode = .run) {
        let key = dateKey(for: date, activity: activity)
        guard dayTypes[key] != type else { return }
        dayTypes[key] = type
        saveToUserDefaults()
    }

    /// The user's explicit choice for a day, or `nil` if they haven't picked
    /// one. Callers combine this with any auto-detected type to resolve what to
    /// display.
    func manualDayType(for date: Date, activity: ActivityMode = .run) -> DayType? {
        dayTypes[dateKey(for: date, activity: activity)]
    }

    func getDayType(for date: Date, activity: ActivityMode = .run) -> DayType {
        let key = dateKey(for: date, activity: activity)
        return dayTypes[key] ?? .normal
    }
    
    // MARK: Persistence
    
    private static let dateKeyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private func dateKey(for date: Date, activity: ActivityMode) -> String {
        let base = Self.dateKeyFormatter.string(from: date)
        // Running keeps the original unprefixed key for backward compatibility;
        // cycling gets its own namespace so the two never collide.
        return activity == .bike ? "bike_" + base : base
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
    }
}
