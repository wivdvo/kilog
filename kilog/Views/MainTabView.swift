//
//  MainTabView.swift
//  kilog
//

import SwiftUI

// MARK: - Main Tab View

struct MainTabView: View {
    @ObservedObject var healthKitManager: HealthKitManager
    @ObservedObject var dayTypeManager: DayTypeManager
    @ObservedObject var weeklyGoalManager: WeeklyGoalManager
    @ObservedObject var settingsManager: SettingsManager
    @ObservedObject var raceManager: RaceManager
    @ObservedObject var backupManager: BackupManager
    @State private var selectedTab = 0
    
    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Overview", systemImage: "chart.bar", value: 0) {
                HomeView(
                    healthKitManager: healthKitManager,
                    dayTypeManager: dayTypeManager,
                    weeklyGoalManager: weeklyGoalManager,
                    settingsManager: settingsManager,
                    raceManager: raceManager,
                    selectedTab: $selectedTab
                )
            }
            
            Tab("Goals", systemImage: "target", value: 1) {
                NavigationStack {
                    WeeklyGoalsView(
                        weeklyMileage: healthKitManager.weeklyMileage,
                        goalManager: weeklyGoalManager
                    )
                }
            }
            
            Tab("Races", systemImage: "flag.fill", value: 2) {
                RaceView(raceManager: raceManager)
            }
            
            Tab("Settings", systemImage: "gearshape", value: 3) {
                SettingsView(
                    settingsManager: settingsManager,
                    backupManager: backupManager,
                    dayTypeManager: dayTypeManager,
                    weeklyGoalManager: weeklyGoalManager,
                    raceManager: raceManager,
                    healthKitManager: healthKitManager
                )
            }
        }
        .tint(settingsManager.primaryColor)
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}

// MARK: - Preview

#Preview {
    MainTabView(
        healthKitManager: HealthKitManager(),
        dayTypeManager: DayTypeManager(),
        weeklyGoalManager: WeeklyGoalManager(),
        settingsManager: SettingsManager(),
        raceManager: RaceManager(),
        backupManager: BackupManager()
    )
    .preferredColorScheme(.dark)
}
