//
//  MainTabView.swift
//  kilog
//

import SwiftUI

// MARK: - Main Tab View

struct MainTabView: View {
    var healthKitManager: HealthKitManager
    var dayTypeManager: DayTypeManager
    var weeklyGoalManager: WeeklyGoalManager
    var cyclingWeeklyGoalManager: WeeklyGoalManager
    var settingsManager: SettingsManager
    var raceManager: RaceManager
    @State private var selectedTab = 0
    
    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Overview", systemImage: "chart.bar", value: 0) {
                HomeView(
                    healthKitManager: healthKitManager,
                    dayTypeManager: dayTypeManager,
                    weeklyGoalManager: weeklyGoalManager,
                    cyclingWeeklyGoalManager: cyclingWeeklyGoalManager,
                    settingsManager: settingsManager,
                    raceManager: raceManager,
                    selectedTab: $selectedTab
                )
            }
            
            Tab("Goals", systemImage: "target", value: 1) {
                NavigationStack {
                    GoalsView(
                        healthKitManager: healthKitManager,
                        runGoalManager: weeklyGoalManager,
                        cyclingGoalManager: cyclingWeeklyGoalManager,
                        settingsManager: settingsManager
                    )
                }
            }
            
            Tab("Races", systemImage: "flag.fill", value: 2) {
                RaceView(raceManager: raceManager)
            }
            
            Tab("Settings", systemImage: "gearshape", value: 3) {
                SettingsView(
                    settingsManager: settingsManager,
                    dayTypeManager: dayTypeManager,
                    weeklyGoalManager: weeklyGoalManager,
                    cyclingWeeklyGoalManager: cyclingWeeklyGoalManager,
                    raceManager: raceManager,
                    healthKitManager: healthKitManager
                )
            }
        }
        .tint(settingsManager.primaryColor)
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        // iOS 27 changed the navigation bar's default scroll edge effect from
        // .soft to .hard (a sharp cutoff with a dividing line). Pin it back to
        // .soft so content fades smoothly under the top bar, matching the
        // iOS 26 look and blending with the app's fixed gray background.
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

// MARK: - Preview

#Preview {
    MainTabView(
        healthKitManager: HealthKitManager(),
        dayTypeManager: DayTypeManager(),
        weeklyGoalManager: WeeklyGoalManager(),
        cyclingWeeklyGoalManager: WeeklyGoalManager(namespace: "bike"),
        settingsManager: SettingsManager(),
        raceManager: RaceManager()
    )
    .preferredColorScheme(.dark)
}
