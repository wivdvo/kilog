//
//  MainTabView.swift
//  kilog
//

import SwiftUI

// MARK: - App Tab

enum AppTab: Hashable {
    case overview, history, plan, goals, races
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
    var trainingPlanManager: TrainingPlanManager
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
                    trainingPlanManager: trainingPlanManager,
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

            Tab("Plan", systemImage: "calendar", value: .plan) {
                PlanView(
                    planManager: trainingPlanManager,
                    healthKitManager: healthKitManager,
                    goalManager: weeklyGoalManager,
                    raceManager: raceManager,
                    settingsManager: settingsManager
                )
            }
            // The runs that wait for an answer.
            .badge(trainingPlanManager.plan(healthKitManager: healthKitManager, raceManager: raceManager).openQuestions.count)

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
        raceManager: RaceManager(),
        trainingPlanManager: TrainingPlanManager()
    )
    .preferredColorScheme(.dark)
}
