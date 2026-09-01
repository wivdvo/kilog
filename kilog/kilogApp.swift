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
    @State private var settingsManager = SettingsManager()
    @State private var raceManager = RaceManager()
    @State private var cloudSyncManager = CloudSyncManager()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainTabView(
                healthKitManager: healthKitManager,
                dayTypeManager: dayTypeManager,
                weeklyGoalManager: weeklyGoalManager,
                settingsManager: settingsManager,
                raceManager: raceManager
            )
            .preferredColorScheme(.dark)
            .onChange(of: settingsManager.includeHiking) { _, newValue in
                healthKitManager.includeHiking = newValue
                Task {
                    await healthKitManager.refreshData()
                    weeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
                }
            }
            .onChange(of: settingsManager.includeRunning) { _, newValue in
                healthKitManager.includeRunning = newValue
                Task {
                    await healthKitManager.refreshData()
                    weeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
                }
            }
            .onChange(of: settingsManager.includeCycling) { _, newValue in
                healthKitManager.includeCycling = newValue
                Task {
                    await healthKitManager.refreshData()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    cloudSyncManager.synchronize()
                    if healthKitManager.isAuthorized {
                        Task {
                            await healthKitManager.refreshData()
                            weeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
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
                cloudSyncManager.start(
                    dayTypeManager: dayTypeManager,
                    weeklyGoalManager: weeklyGoalManager,
                    raceManager: raceManager,
                    settingsManager: settingsManager
                )
            }
        }
    }
}
