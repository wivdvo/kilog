//
//  SettingsManager.swift
//  kilog
//

import SwiftUI
import Combine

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
class SettingsManager: ObservableObject {
    @Published var chartLineColor: Color = SettingsManager.defaultChartLineColor {
        didSet { saveToUserDefaults() }
    }
    @Published var goalDotColor: Color = SettingsManager.defaultGoalDotColor {
        didSet { saveToUserDefaults() }
    }
    @Published var normalRunColor: Color = SettingsManager.defaultNormalRunColor {
        didSet { saveToUserDefaults() }
    }
    @Published var workoutColor: Color = SettingsManager.defaultWorkoutColor {
        didSet { saveToUserDefaults() }
    }
    @Published var raceColor: Color = SettingsManager.defaultRaceColor {
        didSet { saveToUserDefaults() }
    }
    @Published var hikeColor: Color = SettingsManager.defaultHikeColor {
        didSet { saveToUserDefaults() }
    }
    @Published var useUniformShapes: Bool = false {
        didSet { saveToUserDefaults() }
    }
    @Published var includeHiking: Bool = true {
        didSet { saveToUserDefaults() }
    }
    @Published var useLargeTitle: Bool = false {
        didSet { saveToUserDefaults() }
    }
    
    private let chartLineColorKey = "settings_chartLineColor_v2"
    private let goalDotColorKey = "settings_goalDotColor"
    private let normalRunColorKey = "settings_normalRunColor_v2"
    private let workoutColorKey = "settings_workoutColor_v2"
    private let raceColorKey = "settings_raceColor_v2"
    private let hikeColorKey = "settings_hikeColor_v2"
    private let useUniformShapesKey = "settings_useUniformShapes"
    private let includeHikingKey = "settings_includeHiking"
    private let useLargeTitleKey = "settings_useLargeTitle"
    private var isLoading = false
    
    init() {
        loadFromUserDefaults()
    }
    
    static let defaultChartLineColor = Color(hex: 0x669D34)
    static let defaultGoalDotColor = Color(hex: 0x999999).opacity(0.5)
    static let defaultNormalRunColor = Color(hex: 0x669D34) //Color(hex: 0x4E7A27)
    static let defaultWorkoutColor = Color(hex: 0x7A219E)
    static let defaultRaceColor = Color(hex: 0xC62828)
    static let defaultHikeColor = Color(hex: 0xFF8D28)

    func resetColors() {
        chartLineColor = Self.defaultChartLineColor
        goalDotColor = Self.defaultGoalDotColor
        normalRunColor = Self.defaultNormalRunColor
        workoutColor = Self.defaultWorkoutColor
        raceColor = Self.defaultRaceColor
        hikeColor = Self.defaultHikeColor
    }

    func color(for dayType: DayType) -> Color {
        switch dayType {
        case .normal:  return normalRunColor
        case .workout: return workoutColor
        case .race:    return raceColor
        case .hike:    return hikeColor
        }
    }
    
    // MARK: - Color Persistence via Color.Resolved (Codable)
    
    private func saveColor(_ color: Color, forKey key: String) {
        let resolved = color.resolve(in: EnvironmentValues())
        if let data = try? JSONEncoder().encode(resolved) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    
    private func loadColor(forKey key: String) -> Color? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let resolved = try? JSONDecoder().decode(Color.Resolved.self, from: data) else {
            return nil
        }
        return Color(resolved)
    }
    
    private func saveToUserDefaults() {
        guard !isLoading else { return }
        saveColor(chartLineColor, forKey: chartLineColorKey)
        saveColor(goalDotColor, forKey: goalDotColorKey)
        saveColor(normalRunColor, forKey: normalRunColorKey)
        saveColor(workoutColor, forKey: workoutColorKey)
        saveColor(raceColor, forKey: raceColorKey)
        saveColor(hikeColor, forKey: hikeColorKey)
        
        let defaults = UserDefaults.standard
        defaults.set(useUniformShapes, forKey: useUniformShapesKey)
        defaults.set(includeHiking, forKey: includeHikingKey)
        defaults.set(useLargeTitle, forKey: useLargeTitleKey)
    }
    
    private func loadFromUserDefaults() {
        isLoading = true
        defer { isLoading = false }
        let defaults = UserDefaults.standard
        
        if let c = loadColor(forKey: chartLineColorKey) { chartLineColor = c }
        if let c = loadColor(forKey: goalDotColorKey) { goalDotColor = c }
        if let c = loadColor(forKey: normalRunColorKey) { normalRunColor = c }
        if let c = loadColor(forKey: workoutColorKey) { workoutColor = c }
        if let c = loadColor(forKey: raceColorKey) { raceColor = c }
        if let c = loadColor(forKey: hikeColorKey) { hikeColor = c }
        
        if defaults.object(forKey: useUniformShapesKey) != nil {
            useUniformShapes = defaults.bool(forKey: useUniformShapesKey)
        }
        if defaults.object(forKey: includeHikingKey) != nil {
            includeHiking = defaults.bool(forKey: includeHikingKey)
        }
        if defaults.object(forKey: useLargeTitleKey) != nil {
            useLargeTitle = defaults.bool(forKey: useLargeTitleKey)
        }
    }
}
