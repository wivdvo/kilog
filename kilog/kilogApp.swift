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
    @State private var healthKitManager = HealthKitManager()
    @State private var dayTypeManager = DayTypeManager()
    @State private var weeklyGoalManager = WeeklyGoalManager()
    @State private var cyclingWeeklyGoalManager = WeeklyGoalManager(namespace: "bike")
    @State private var settingsManager = SettingsManager()
    @State private var raceManager = RaceManager()
    @State private var cloudSyncManager = CloudSyncManager()
    @Environment(\.scenePhase) private var scenePhase

    // Full-screen boot splash shown on cold launch until the first HealthKit
    // load finishes (or a hard timeout).
    @State private var isBooting = true

    /// Keeps the splash up until data is ready, then fades it out. Never hangs:
    /// bails after 5s, and skips the wait entirely if HealthKit is unavailable.
    private func runBootSplash() async {
        let start = Date()
        if HKHealthStore.isHealthDataAvailable() {
            let deadline = start.addingTimeInterval(5)
            while !healthKitManager.hasLoadedOnce && Date() < deadline {
                do { try await Task.sleep(for: .milliseconds(50)) }
                catch { return }
            }
        }
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.35)) {
            isBooting = false
        }
    }

    // Re-assess completed weeks for both activities against their own mileage.
    private func assessGoals() {
        weeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
        cyclingWeeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.cyclingWeeklyMileage)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                MainTabView(
                    healthKitManager: healthKitManager,
                    dayTypeManager: dayTypeManager,
                    weeklyGoalManager: weeklyGoalManager,
                    cyclingWeeklyGoalManager: cyclingWeeklyGoalManager,
                    settingsManager: settingsManager,
                    raceManager: raceManager
                )

                if isBooting {
                    BootLoadingView()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .task { await runBootSplash() }
            .preferredColorScheme(.dark)
            .onChange(of: settingsManager.includeHiking) { _, newValue in
                healthKitManager.includeHiking = newValue
                Task {
                    if await healthKitManager.refreshData() {
                        assessGoals()
                    }
                }
            }
            .onChange(of: settingsManager.includeWalking) { _, newValue in
                healthKitManager.includeWalking = newValue
                Task {
                    if await healthKitManager.refreshData() {
                        assessGoals()
                    }
                }
            }
            .onChange(of: settingsManager.includeRunning) { _, newValue in
                healthKitManager.includeRunning = newValue
                Task {
                    if await healthKitManager.refreshData() {
                        assessGoals()
                    }
                }
            }
            .onChange(of: settingsManager.includeCycling) { _, newValue in
                healthKitManager.includeCycling = newValue
                Task {
                    if await healthKitManager.refreshData() {
                        assessGoals()
                    }
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    cloudSyncManager.synchronize()
                    if healthKitManager.isAuthorized {
                        Task {
                            if await healthKitManager.refreshData() {
                                assessGoals()
                            }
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

// MARK: - Boot Loading Screen

/// Full-screen launch splash: a centered spinner over the app's dark
/// background. Shown by `kilogApp` while the first data load runs.
private struct BootLoadingView: View {
    var body: some View {
        ZStack {
            Color(white: 0.12).ignoresSafeArea()
            BootSpinner()
        }
    }
}

/// Crisp, vector-drawn loading spinner that stays sharp at any size, unlike the
/// stock `ProgressView` activity indicator.
private struct BootSpinner: View {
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
