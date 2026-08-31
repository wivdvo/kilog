//
//  SettingsManager.swift
//  kilog
//

import SwiftUI
import Observation

// MARK: - Color Hex Extension

extension Color {
    init(hex: Int) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}

// MARK: - Settings Manager
@MainActor
@Observable
class SettingsManager {
    // Fixed theme colors. No longer user-customizable, but still used
    // throughout the app to color run types and accents.
    let primaryColor = SettingsManager.defaultPrimaryColor
    let goalDotColor = SettingsManager.defaultGoalDotColor
    let workoutColor = SettingsManager.defaultWorkoutColor
    let raceColor = SettingsManager.defaultRaceColor
    let hikeColor = SettingsManager.defaultHikeColor

    var useUniformShapes: Bool = false {
        didSet { saveToUserDefaults() }
    }
    var includeHiking: Bool = true {
        didSet { saveToUserDefaults() }
    }
    var autoDetectHikes: Bool = true {
        didSet { saveToUserDefaults() }
    }
    var hideGoalMarkersWhenMet: Bool = true {
        didSet { saveToUserDefaults() }
    }

    private let useUniformShapesKey = "settings_useUniformShapes"
    private let includeHikingKey = "settings_includeHiking"
    private let autoDetectHikesKey = "settings_autoDetectHikes"
    private let hideGoalMarkersWhenMetKey = "settings_hideGoalMarkersWhenMet"
    @ObservationIgnored private var isLoading = false

    init() {
        loadFromUserDefaults()
    }

    static let defaultPrimaryColor = Color(hex: 0x669D34)
    static let defaultGoalDotColor = Color(hex: 0x999999).opacity(0.5)
    static let defaultWorkoutColor = Color(hex: 0x982ABC)
    static let defaultRaceColor = Color(hex: 0xC62828)
    static let defaultHikeColor = Color(hex: 0xFF8D28)

    func color(for dayType: DayType) -> Color {
        switch dayType {
        case .normal:  return primaryColor
        case .workout: return workoutColor
        case .race:    return raceColor
        case .hike:    return hikeColor
        }
    }

    // MARK: - Persistence

    /// Reload settings from local defaults (after an iCloud sync merge).
    func reload() {
        loadFromUserDefaults()
    }

    private func saveToUserDefaults() {
        guard !isLoading else { return }
        let defaults = UserDefaults.standard
        let store = CloudSyncManager.store
        defaults.set(useUniformShapes, forKey: useUniformShapesKey)
        defaults.set(includeHiking, forKey: includeHikingKey)
        defaults.set(autoDetectHikes, forKey: autoDetectHikesKey)
        defaults.set(hideGoalMarkersWhenMet, forKey: hideGoalMarkersWhenMetKey)

        store.set(useUniformShapes, forKey: useUniformShapesKey)
        store.set(includeHiking, forKey: includeHikingKey)
        store.set(autoDetectHikes, forKey: autoDetectHikesKey)
        store.set(hideGoalMarkersWhenMet, forKey: hideGoalMarkersWhenMetKey)
    }

    private func loadFromUserDefaults() {
        isLoading = true
        defer { isLoading = false }
        let defaults = UserDefaults.standard

        if defaults.object(forKey: useUniformShapesKey) != nil {
            useUniformShapes = defaults.bool(forKey: useUniformShapesKey)
        }
        if defaults.object(forKey: includeHikingKey) != nil {
            includeHiking = defaults.bool(forKey: includeHikingKey)
        }
        if defaults.object(forKey: autoDetectHikesKey) != nil {
            autoDetectHikes = defaults.bool(forKey: autoDetectHikesKey)
        }
        if defaults.object(forKey: hideGoalMarkersWhenMetKey) != nil {
            hideGoalMarkersWhenMet = defaults.bool(forKey: hideGoalMarkersWhenMetKey)
        }
    }
}
