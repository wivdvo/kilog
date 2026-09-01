//
//  kilogApp.swift
//  kilog
//
//  Created by Willem van der Vorst on 08.04.26.
//

import SwiftUI

@main
struct kilogApp: App {
    @State private var healthKitManager = HealthKitManager()
    @State private var dayTypeManager = DayTypeManager()
    @State private var weeklyGoalManager = WeeklyGoalManager()
    @State private var cyclingWeeklyGoalManager = WeeklyGoalManager(namespace: "bike")
    @State private var settingsManager = SettingsManager()
    @State private var raceManager = RaceManager()
    @State private var cloudSyncManager = CloudSyncManager()
    @Environment(\.scenePhase) private var scenePhase

    // Re-assess completed weeks for both activities against their own mileage.
    private func assessGoals() {
        weeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
        cyclingWeeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.cyclingWeeklyMileage)
    }

    var body: some Scene {
        WindowGroup {
            MainTabView(
                healthKitManager: healthKitManager,
                dayTypeManager: dayTypeManager,
                weeklyGoalManager: weeklyGoalManager,
                cyclingWeeklyGoalManager: cyclingWeeklyGoalManager,
                settingsManager: settingsManager,
                raceManager: raceManager
            )
            .preferredColorScheme(.dark)
            .onChange(of: settingsManager.includeHiking) { _, newValue in
                healthKitManager.includeHiking = newValue
                Task {
                    await healthKitManager.refreshData()
                    assessGoals()
                }
            }
            .onChange(of: settingsManager.includeWalking) { _, newValue in
                healthKitManager.includeWalking = newValue
                Task {
                    await healthKitManager.refreshData()
                    assessGoals()
                }
            }
            .onChange(of: settingsManager.includeRunning) { _, newValue in
                healthKitManager.includeRunning = newValue
                Task {
                    await healthKitManager.refreshData()
                    assessGoals()
                }
            }
            .onChange(of: settingsManager.includeCycling) { _, newValue in
                healthKitManager.includeCycling = newValue
                Task {
                    await healthKitManager.refreshData()
                    assessGoals()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    cloudSyncManager.synchronize()
                    if healthKitManager.isAuthorized {
                        Task {
                            await healthKitManager.refreshData()
                            assessGoals()
                        }
                    }
                }
                if newPhase == .background {
                    cloudSyncManager.synchronize()
                }
            }
            .task {
                healthKitManager.includeRunning = settingsManager.includeRunning
                healthKitManager.includeCycling = settingsManager.includeCycling
                healthKitManager.includeHiking = settingsManager.includeHiking
                healthKitManager.includeWalking = settingsManager.includeWalking
                cloudSyncManager.start(
                    dayTypeManager: dayTypeManager,
                    weeklyGoalManager: weeklyGoalManager,
                    cyclingWeeklyGoalManager: cyclingWeeklyGoalManager,
                    raceManager: raceManager,
                    settingsManager: settingsManager
                )
            }
        }
    }
}
