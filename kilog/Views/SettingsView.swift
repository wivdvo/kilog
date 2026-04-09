//
//  SettingsView.swift
//  kilog
//

import SwiftUI

// MARK: - Settings View

struct SettingsView: View {
    @ObservedObject var settingsManager: SettingsManager
    
    var body: some View {
        NavigationStack {
            List {
                Section("Chart") {
                    ColorPicker("Line Color", selection: $settingsManager.chartLineColor, supportsOpacity: false)
                        .listRowBackground(Color(white: 0.18))
                    ColorPicker("Goal Marker", selection: $settingsManager.goalDotColor, supportsOpacity: true)
                        .listRowBackground(Color(white: 0.18))
                }
                
                Section("Run Type Colors") {
                    ColorPicker("Normal Run", selection: $settingsManager.normalRunColor, supportsOpacity: false)
                        .listRowBackground(Color(white: 0.18))
                    ColorPicker("Long Run", selection: $settingsManager.longRunColor, supportsOpacity: false)
                        .listRowBackground(Color(white: 0.18))
                    ColorPicker("Workout", selection: $settingsManager.workoutColor, supportsOpacity: false)
                        .listRowBackground(Color(white: 0.18))
                    ColorPicker("Hike", selection: $settingsManager.hikeColor, supportsOpacity: false)
                        .listRowBackground(Color(white: 0.18))
                }
                
                Section {
                    Toggle("Uniform Shapes", isOn: $settingsManager.useUniformShapes)
                        .listRowBackground(Color(white: 0.18))
                } header: {
                    Text("Display")
                } footer: {
                    Text("When on, all run types use circles instead of different shapes.")
                }
                
                Section {
                    Toggle("Include Hiking", isOn: $settingsManager.includeHiking)
                        .listRowBackground(Color(white: 0.18))
                } header: {
                    Text("Data Sources")
                } footer: {
                    Text("When on, hiking distance is added to your running totals.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(Color(white: 0.12))
        }
    }
}
