//
//  SettingsManager.swift
//  kilog
//

import SwiftUI
import Combine

// MARK: - Settings Manager
@MainActor
class SettingsManager: ObservableObject {
    @Published var chartLineColor: Color = .white {
        didSet { saveToUserDefaults() }
    }
    @Published var goalDotColor: Color = Color.gray.opacity(0.5) {
        didSet { saveToUserDefaults() }
    }
    @Published var normalRunColor: Color = .green {
        didSet { saveToUserDefaults() }
    }
    @Published var workoutColor: Color = .red {
        didSet { saveToUserDefaults() }
    }
    @Published var longRunColor: Color = .blue {
        didSet { saveToUserDefaults() }
    }
    @Published var hikeColor: Color = .orange {
        didSet { saveToUserDefaults() }
    }
    @Published var useUniformShapes: Bool = false {
        didSet { saveToUserDefaults() }
    }
    @Published var includeHiking: Bool = true {
        didSet { saveToUserDefaults() }
    }
    
    private let chartLineColorKey = "settings_chartLineColor_v2"
    private let goalDotColorKey = "settings_goalDotColor"
    private let normalRunColorKey = "settings_normalRunColor_v2"
    private let workoutColorKey = "settings_workoutColor_v2"
    private let longRunColorKey = "settings_longRunColor_v2"
    private let hikeColorKey = "settings_hikeColor_v2"
    private let useUniformShapesKey = "settings_useUniformShapes"
    private let includeHikingKey = "settings_includeHiking"
    private var isLoading = false
    
    init() {
        loadFromUserDefaults()
    }
    
    func color(for dayType: DayType) -> Color {
        switch dayType {
        case .normal:  return normalRunColor
        case .workout: return workoutColor
        case .long:    return longRunColor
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
        saveColor(longRunColor, forKey: longRunColorKey)
        saveColor(hikeColor, forKey: hikeColorKey)
        
        let defaults = UserDefaults.standard
        defaults.set(useUniformShapes, forKey: useUniformShapesKey)
        defaults.set(includeHiking, forKey: includeHikingKey)
    }
    
    private func loadFromUserDefaults() {
        isLoading = true
        defer { isLoading = false }
        let defaults = UserDefaults.standard
        
        if let c = loadColor(forKey: chartLineColorKey) { chartLineColor = c }
        if let c = loadColor(forKey: goalDotColorKey) { goalDotColor = c }
        if let c = loadColor(forKey: normalRunColorKey) { normalRunColor = c }
        if let c = loadColor(forKey: workoutColorKey) { workoutColor = c }
        if let c = loadColor(forKey: longRunColorKey) { longRunColor = c }
        if let c = loadColor(forKey: hikeColorKey) { hikeColor = c }
        
        if defaults.object(forKey: useUniformShapesKey) != nil {
            useUniformShapes = defaults.bool(forKey: useUniformShapesKey)
        }
        if defaults.object(forKey: includeHikingKey) != nil {
            includeHiking = defaults.bool(forKey: includeHikingKey)
        }
    }
}
