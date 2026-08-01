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
    @State private var backupManager = BackupManager()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainTabView(
                healthKitManager: healthKitManager,
                dayTypeManager: dayTypeManager,
                weeklyGoalManager: weeklyGoalManager,
                settingsManager: settingsManager,
                raceManager: raceManager,
                backupManager: backupManager
            )
            .preferredColorScheme(.dark)
            .onChange(of: settingsManager.includeHiking) { _, newValue in
                healthKitManager.includeHiking = newValue
                Task {
                    await healthKitManager.refreshData()
                    weeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active && healthKitManager.isAuthorized {
                    Task {
                        await healthKitManager.refreshData()
                        weeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
                    }
                }
                if newPhase == .background && backupManager.isBackupEnabled {
                    backupManager.performBackup(
                        dayTypeManager: dayTypeManager,
                        weeklyGoalManager: weeklyGoalManager,
                        raceManager: raceManager,
                        settingsManager: settingsManager
                    )
                }
            }
            .task {
                healthKitManager.includeHiking = settingsManager.includeHiking
            }
        }
    }
}
