//
//  MainTabView.swift
//  kilog
//

import SwiftUI

// MARK: - App Tab

enum AppTab: Hashable {
    case overview, history, goals, races, settings
}

// MARK: - Main Tab View

struct MainTabView: View {
    var healthKitManager: HealthKitManager
    var historyStore: HistoryStore
    var dayTypeManager: DayTypeManager
    var weeklyGoalManager: WeeklyGoalManager
    var cyclingWeeklyGoalManager: WeeklyGoalManager
    var settingsManager: SettingsManager
    var raceManager: RaceManager
    @State private var selectedTab: AppTab = .overview
    
    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Overview", systemImage: "chart.bar", value: .overview) {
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
            
            Tab("History", systemImage: "chart.xyaxis.line", value: .history) {
                HistoryView(
                    healthKitManager: healthKitManager,
                    historyStore: historyStore,
                    settingsManager: settingsManager
                )
            }

            Tab("Goals", systemImage: "target", value: .goals) {
                NavigationStack {
                    GoalsView(
                        healthKitManager: healthKitManager,
                        runGoalManager: weeklyGoalManager,
                        cyclingGoalManager: cyclingWeeklyGoalManager,
                        settingsManager: settingsManager,
                        raceManager: raceManager
                    )
                }
            }
            
            Tab("Races", systemImage: "flag.fill", value: .races) {
                RaceView(
                    raceManager: raceManager,
                    healthKitManager: healthKitManager,
                    historyStore: historyStore,
                    settingsManager: settingsManager
                )
            }
            
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsView(
                    settingsManager: settingsManager,
                    weeklyGoalManager: weeklyGoalManager,
                    cyclingWeeklyGoalManager: cyclingWeeklyGoalManager,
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
        // iOS 26 look and blending with the app's flat background.
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

// MARK: - Preview

#Preview {
    MainTabView(
        healthKitManager: HealthKitManager(),
        historyStore: HistoryStore(),
        dayTypeManager: DayTypeManager(),
        weeklyGoalManager: WeeklyGoalManager(),
        cyclingWeeklyGoalManager: WeeklyGoalManager(namespace: "bike"),
        settingsManager: SettingsManager(),
        raceManager: RaceManager()
    )
    .preferredColorScheme(.dark)
}
