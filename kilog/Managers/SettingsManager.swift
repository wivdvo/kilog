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

    var includeRunning: Bool = true {
        didSet { saveToUserDefaults() }
    }
    var includeCycling: Bool = true {
        didSet { saveToUserDefaults() }
    }
    var includeHiking: Bool = true {
        didSet { saveToUserDefaults() }
    }
    var includeWalking: Bool = false {
        didSet { saveToUserDefaults() }
    }
    var hideGoalMarkersWhenMet: Bool = true {
        didSet { saveToUserDefaults() }
    }

    private let includeRunningKey = "settings_includeRunning"
    private let includeCyclingKey = "settings_includeCycling"
    private let includeHikingKey = "settings_includeHiking"
    private let includeWalkingKey = "settings_includeWalking"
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
        case .normal:  return primaryColor   // green
        case .trail:   return primaryColor   // green
        case .walk:    return hikeColor       // orange
        case .hike:    return hikeColor       // orange
        case .workout: return workoutColor    // purple
        case .race:    return workoutColor    // purple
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
        defaults.set(includeRunning, forKey: includeRunningKey)
        defaults.set(includeCycling, forKey: includeCyclingKey)
        defaults.set(includeHiking, forKey: includeHikingKey)
        defaults.set(includeWalking, forKey: includeWalkingKey)
        defaults.set(hideGoalMarkersWhenMet, forKey: hideGoalMarkersWhenMetKey)

        store.set(includeRunning, forKey: includeRunningKey)
        store.set(includeCycling, forKey: includeCyclingKey)
        store.set(includeHiking, forKey: includeHikingKey)
        store.set(includeWalking, forKey: includeWalkingKey)
        store.set(hideGoalMarkersWhenMet, forKey: hideGoalMarkersWhenMetKey)
    }

    private func loadFromUserDefaults() {
        isLoading = true
        defer { isLoading = false }
        let defaults = UserDefaults.standard

        if defaults.object(forKey: includeRunningKey) != nil {
            includeRunning = defaults.bool(forKey: includeRunningKey)
        }
        if defaults.object(forKey: includeCyclingKey) != nil {
            includeCycling = defaults.bool(forKey: includeCyclingKey)
        }
        if defaults.object(forKey: includeHikingKey) != nil {
            includeHiking = defaults.bool(forKey: includeHikingKey)
        }
        if defaults.object(forKey: includeWalkingKey) != nil {
            includeWalking = defaults.bool(forKey: includeWalkingKey)
        }
        if defaults.object(forKey: hideGoalMarkersWhenMetKey) != nil {
            hideGoalMarkersWhenMet = defaults.bool(forKey: hideGoalMarkersWhenMetKey)
        }
    }
}
