//
//  kilogApp.swift
//  kilog
//
//  Created by Willem van der Vorst on 08.04.26.
//

import SwiftUI

@main
struct kilogApp: App {
    @StateObject private var healthKitManager = HealthKitManager()
    @StateObject private var dayTypeManager = DayTypeManager()
    @StateObject private var weeklyGoalManager = WeeklyGoalManager()
    @StateObject private var settingsManager = SettingsManager()
    @StateObject private var raceManager = RaceManager()
    @StateObject private var backupManager = BackupManager()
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
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active && healthKitManager.isAuthorized {
                    Task {
                        await healthKitManager.refreshData()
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
