//
//  kilogApp.swift
//  kilog
//
//  Created by Willem van der Vorst on 08.04.26.
//

import SwiftUI
import HealthKit

@main
struct kilogApp: App {
    @State private var healthKitManager: HealthKitManager
    @State private var historyStore: HistoryStore
    @State private var dayTypeManager = DayTypeManager()
    @State private var weeklyGoalManager: WeeklyGoalManager
    @State private var cyclingWeeklyGoalManager: WeeklyGoalManager
    @State private var settingsManager: SettingsManager
    @State private var raceManager = RaceManager()
    @State private var trainingPlanManager = TrainingPlanManager()
    @State private var cloudSyncManager = CloudSyncManager()
    private let weekUpdater: WeekUpdater
    @Environment(\.scenePhase) private var scenePhase

    @State private var unlockRevision = 0

    init() {
        #if DEBUG
        let isDemo = DemoHealthData.isEnabled
        let healthKitManager = isDemo ? DemoHealthData.healthKitManager() : HealthKitManager()
        let historyStore = isDemo ? DemoHealthData.historyStore() : HistoryStore()
        #else
        let healthKitManager = HealthKitManager()
        let historyStore = HistoryStore()
        #endif
        let runGoalManager = WeeklyGoalManager()
        let cyclingGoalManager = WeeklyGoalManager(namespace: "bike")
        let settingsManager = SettingsManager()
        _healthKitManager = State(initialValue: healthKitManager)
        _historyStore = State(initialValue: historyStore)
        _weeklyGoalManager = State(initialValue: runGoalManager)
        _cyclingWeeklyGoalManager = State(initialValue: cyclingGoalManager)
        _settingsManager = State(initialValue: settingsManager)

        // Here rather than in a view: HealthKit can launch the app in the
        // background, without showing any.
        let weekUpdater = WeekUpdater(healthKitManager: healthKitManager, runGoalManager: runGoalManager,
                                      cyclingGoalManager: cyclingGoalManager, settingsManager: settingsManager)
        self.weekUpdater = weekUpdater
        Task { await weekUpdater.observeWorkouts() }
    }

    private struct ForegroundRequest: Equatable {
        let active: Bool
        let activities: [Bool]
        let unlockRevision: Int
    }

    private var foregroundRequest: ForegroundRequest {
        ForegroundRequest(
            active: scenePhase == .active,
            activities: [settingsManager.includeRunning, settingsManager.includeCycling,
                         settingsManager.includeHiking, settingsManager.includeWalking],
            unlockRevision: unlockRevision
        )
    }

    var body: some Scene {
        WindowGroup {
            MainTabView(
                healthKitManager: healthKitManager,
                historyStore: historyStore,
                dayTypeManager: dayTypeManager,
                weeklyGoalManager: weeklyGoalManager,
                cyclingWeeklyGoalManager: cyclingWeeklyGoalManager,
                settingsManager: settingsManager,
                raceManager: raceManager,
                trainingPlanManager: trainingPlanManager
            )
            .preferredColorScheme(.dark)
            .onChange(of: healthKitManager.refreshRevision) { _, _ in
                weekUpdater.healthDataRefreshed()
                // For the first launch, when access was only just granted.
                Task { await weekUpdater.observeWorkouts() }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background {
                    // Goals may have changed.
                    weekUpdater.updateWidget()
                    healthKitManager.enterBackground()
                    historyStore.cancel()
                    cloudSyncManager.synchronize()
                }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.protectedDataDidBecomeAvailableNotification
            )) { _ in
                unlockRevision += 1
            }
            .task(id: foregroundRequest) {
                guard scenePhase == .active else { return }
                healthKitManager.includeActivities(from: settingsManager)
                cloudSyncManager.synchronize()
                await healthKitManager.activate()
            }
            .task {
                healthKitManager.includeActivities(from: settingsManager)
                cloudSyncManager.start(
                    dayTypeManager: dayTypeManager,
                    weeklyGoalManager: weeklyGoalManager,
                    cyclingWeeklyGoalManager: cyclingWeeklyGoalManager,
                    raceManager: raceManager,
                    settingsManager: settingsManager,
                    trainingPlanManager: trainingPlanManager
                )
            }
        }
    }
}

// MARK: - Loading Spinner

/// Crisp, vector-drawn loading spinner that stays sharp at any size, unlike the
/// stock `ProgressView` activity indicator. Used by `HomeView`'s inline loading
/// state while the first HealthKit load runs.
struct BootSpinner: View {
    @State private var spinning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .frame(width: 32, height: 32)
            .rotationEffect(.degrees(spinning ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: spinning)
            .onAppear { spinning = true }
    }
}


// Keep fast startup transitions on the plain background. The task is cancelled
// when loading finishes, so a delayed spinner cannot appear over loaded content.
struct StartupLoadingView: View {
    @State private var showSpinner = false

    var body: some View {
        ZStack {
            AppBackground()
            if showSpinner {
                BootSpinner()
                    .accessibilityLabel("Loading Health data")
                    .accessibilityIdentifier("startupSpinner")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("startupLoading")
        .task {
            do { try await Task.sleep(for: .milliseconds(300)) }
            catch { return }
            showSpinner = true
        }
    }
}
