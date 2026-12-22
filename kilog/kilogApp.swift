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
    @State private var weeklyGoalManager = WeeklyGoalManager()
    @State private var cyclingWeeklyGoalManager = WeeklyGoalManager(namespace: "bike")
    @State private var settingsManager = SettingsManager()
    @State private var raceManager = RaceManager()
    @State private var trainingPlanManager = TrainingPlanManager()
    @State private var cloudSyncManager = CloudSyncManager()
    @Environment(\.scenePhase) private var scenePhase

    @State private var unlockRevision = 0

    init() {
        #if DEBUG
        if DemoHealthData.isEnabled {
            _healthKitManager = State(initialValue: DemoHealthData.healthKitManager())
            _historyStore = State(initialValue: DemoHealthData.historyStore())
            return
        }
        #endif
        _healthKitManager = State(initialValue: HealthKitManager())
        _historyStore = State(initialValue: HistoryStore())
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

    // Re-assess completed weeks for both activities against their own mileage.
    private func assessGoals() {
        weeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
        cyclingWeeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.cyclingWeeklyMileage)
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
                assessGoals()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background {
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
                healthKitManager.includeRunning = settingsManager.includeRunning
                healthKitManager.includeCycling = settingsManager.includeCycling
                healthKitManager.includeHiking = settingsManager.includeHiking
                healthKitManager.includeWalking = settingsManager.includeWalking
                cloudSyncManager.synchronize()
                await healthKitManager.activate()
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
