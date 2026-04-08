//
//  SettingsView.swift
//  kilog
//

import SwiftUI

struct SettingsView: View {
    @ObservedObject var settingsManager: SettingsManager
    
    var body: some View {
        NavigationStack {
            List {
                Section("Chart") {
                    ColorPicker("Line Color", selection: $settingsManager.chartLineColor, supportsOpacity: false)
                    ColorPicker("Goal Marker", selection: $settingsManager.goalDotColor, supportsOpacity: true)
                }
                
                Section("Run Type Colors") {
                    ColorPicker("Normal Run", selection: $settingsManager.normalRunColor, supportsOpacity: false)
                    ColorPicker("Long Run", selection: $settingsManager.longRunColor, supportsOpacity: false)
                    ColorPicker("Workout", selection: $settingsManager.workoutColor, supportsOpacity: false)
                    ColorPicker("Hike", selection: $settingsManager.hikeColor, supportsOpacity: false)
                }
                
                Section {
                    Toggle("Uniform Shapes", isOn: $settingsManager.useUniformShapes)
                } header: {
                    Text("Display")
                } footer: {
                    Text("When on, all run types use circles instead of different shapes.")
                }
                
                Section {
                    Toggle("Include Hiking", isOn: $settingsManager.includeHiking)
                } header: {
                    Text("Data Sources")
                } footer: {
                    Text("When on, hiking distance is added to your running totals.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
