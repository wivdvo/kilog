//
//  HomeView.swift
//  kilog
//

import SwiftUI
import Charts
import HealthKit

private let currentWeekKeyFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    return f
}()

// MARK: - Home View

struct HomeView: View {
    var healthKitManager: HealthKitManager
    var dayTypeManager: DayTypeManager
    var weeklyGoalManager: WeeklyGoalManager
    var cyclingWeeklyGoalManager: WeeklyGoalManager
    var settingsManager: SettingsManager
    var raceManager: RaceManager
    var trainingPlanManager: TrainingPlanManager
    @Binding var selectedTab: AppTab
    // The reminder last dismissed for each activity (see `goalReminderKey`).
    @AppStorage("dismissedGoalReminder_run") private var dismissedRunReminder = ""
    @AppStorage("dismissedGoalReminder_bike") private var dismissedBikeReminder = ""
    @State private var showingSettings = false
    // Persisted so the app reopens on whichever activity was last shown.
    @AppStorage("selectedActivity") private var selectedActivity: ActivityMode = .run

    // MARK: Computed Properties

    // The pill switcher is only shown when both activities are enabled.
    private var showActivityPicker: Bool {
        settingsManager.includeRunning && settingsManager.includeCycling
    }

    // Which activity's data to display. When only one activity is enabled the
    // stored selection is ignored so we always show the available one.
    private var activity: ActivityMode {
        if settingsManager.includeRunning && settingsManager.includeCycling {
            return selectedActivity
        }
        return settingsManager.includeCycling && !settingsManager.includeRunning ? .bike : .run
    }

    // The goal manager for the current activity — running and cycling keep
    // entirely separate goals and streaks.
    private var goalManager: WeeklyGoalManager {
        activity == .bike ? cyclingWeeklyGoalManager : weeklyGoalManager
    }

    private var displayedWeeklyMileage: [WeeklyMileage] {
        healthKitManager.weeklyMileage(for: activity)
    }

    private var displayedDailyMileage: [DailyMileage] {
        healthKitManager.dailyMileage(for: activity)
    }

    // Auto-detected day types for the current activity. Running flags mostly-
    // hiking and mostly-walking days, and days with a race from the Races tab;
    // cycling flags mostly-indoor days with the same orange circle used for hikes.
    private var autoTypes: [Date: DayType] {
        var map: [Date: DayType] = [:]
        switch activity {
        case .run:
            for date in healthKitManager.autoHikeDates { map[date] = .hike }
            for date in healthKitManager.autoWalkDates { map[date] = .walk }
            for date in raceManager.raceDays { map[date] = .race }
        case .bike:
            for date in healthKitManager.autoIndoorCycleDates { map[date] = .hike }
        }
        return map
    }

    private var currentWeek: WeeklyMileage? {
        let today = Date()
        return displayedWeeklyMileage.first { week in
            week.weekStartDate <= today && today < week.weekEndDate
        }
    }
    
    private var isSunday: Bool {
        Calendar.current.component(.weekday, from: Date()) == 1
    }

    /// Identifies the current goal reminder. There is one per week plus a last
    /// one on Sunday, so a dismissal lasts until the next of those. Nil until
    /// the week's data has loaded.
    private var goalReminderKey: String? {
        guard let currentWeek else { return nil }
        let week = currentWeekKeyFormatter.string(from: currentWeek.weekStartDate)
        return isSunday ? week + "_sunday" : week
    }

    private var shouldShowGoalBanner: Bool {
        guard let currentWeek, let goalReminderKey else { return false }
        return goalManager.getGoal(for: currentWeek.weekStartDate) == nil
            && goalReminderKey != (activity == .bike ? dismissedBikeReminder : dismissedRunReminder)
    }

    private func dismissGoalReminder() {
        guard let goalReminderKey else { return }
        if activity == .bike {
            dismissedBikeReminder = goalReminderKey
        } else {
            dismissedRunReminder = goalReminderKey
        }
    }
    
    // MARK: Body

    // The main scrolling content, shown once the first load has completed (or
    // when Health access hasn't been granted yet).
    private var contentScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    Text("kilog")
                        .font(.largeTitle)
                        .bold()
                    Spacer()
                    if showActivityPicker {
                        Picker("Activity", selection: $selectedActivity) {
                            ForEach(ActivityMode.allCases, id: \.self) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                    if let race = raceManager.soonestUpcomingRace {
                        if showActivityPicker { Spacer() }
                        Text(raceManager.countdownText(for: race))
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                }

                if healthKitManager.isAuthorized {
                    if healthKitManager.refreshError != nil || healthKitManager.authorizationError != nil {
                        HStack {
                            Text("Couldn’t update Health data. Showing the last loaded distances.")
                                .font(.footnote)
                            Button("Retry") { Task { await healthKitManager.activate() } }
                        }
                        .foregroundStyle(.secondary)
                    }
                    if healthKitManager.foundNoDistance {
                        NoDistanceHint()
                    }
                    // Goal Setting Banner
                    if shouldShowGoalBanner {
                        GoalBannerView(
                            selectedTab: $selectedTab,
                            onDismiss: dismissGoalReminder
                        )
                    }

                    // Weekly Mileage Chart
                    WeeklyDistanceChart(
                        weeklyMileage: displayedWeeklyMileage,
                        weeklyGoalManager: goalManager,
                        settingsManager: settingsManager
                    )

                    // Daily Distance View
                    DailyDistanceView(
                        dailyMileage: displayedDailyMileage,
                        dayTypeManager: dayTypeManager,
                        settingsManager: settingsManager,
                        activity: activity,
                        autoTypes: autoTypes,
                        gymDays: activity == .run
                            ? trainingPlanManager.markedGymDays.union(healthKitManager.strengthDays) : []
                    )
                    .padding()
                    .glowCard()
                } else {
                    HealthAccessPrompt(healthKitManager: healthKitManager)
                }

                settingsButton
            }
            .padding()
            .cardGlows()
        }
        .refreshable {
            // SwiftUI can cancel this action when the view updates mid-refresh,
            // so the work runs in a task of its own.
            await Task { await healthKitManager.activate() }.value
        }
    }

    private var settingsButton: some View {
        Button("Settings", systemImage: "gearshape") { showingSettings = true }
            .buttonStyle(PillButtonStyle())
    }

    var body: some View {
        NavigationStack {
            Group {
                if healthKitManager.accessState == .checking ||
                    (healthKitManager.isAuthorized && !healthKitManager.hasLoadedOnce &&
                     healthKitManager.refreshError == nil) {
                    StartupLoadingView()
                } else if !healthKitManager.hasLoadedOnce &&
                            (healthKitManager.accessState == .failed ||
                             healthKitManager.accessState == .unavailable ||
                             healthKitManager.refreshError != nil) {
                    VStack {
                        ContentUnavailableView {
                            Label("Health data unavailable", systemImage: "heart.slash")
                        } description: {
                            Text("Your data could not be loaded. Unlock your iPhone and try again.")
                        } actions: {
                            Button("Try Again") { Task { await healthKitManager.activate() } }
                        }
                        settingsButton
                    }
                    .padding()
                } else {
                    contentScrollView
                }
            }
            .appBackground()
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            // Not on the button: Settings would close when the content around the
            // button is replaced, such as while Health data loads.
            .navigationDestination(isPresented: $showingSettings) {
                SettingsView(
                    settingsManager: settingsManager,
                    weeklyGoalManager: weeklyGoalManager,
                    cyclingWeeklyGoalManager: cyclingWeeklyGoalManager,
                    healthKitManager: healthKitManager
                )
            }
        }
    }
}

// MARK: - Weekly Distance Chart

private struct WeeklyDistanceChart: View {
    let weeklyMileage: [WeeklyMileage]
    var weeklyGoalManager: WeeklyGoalManager
    var settingsManager: SettingsManager
    @State private var selectedDate: Date?

    private var selectedWeek: WeeklyMileage? {
        if let selectedDate = selectedDate {
            return weeklyMileage.min(by: {
                abs($0.weekStartDate.timeIntervalSince(selectedDate)) < abs($1.weekStartDate.timeIntervalSince(selectedDate))
            })
        }
        let today = Date()
        return weeklyMileage.first { $0.weekStartDate <= today && today < $0.weekEndDate }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Weekly Distance")
                .font(.title2)
                .bold()

            if weeklyMileage.isEmpty {
                Text("No data available")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 40)
            } else {
                Chart {
                    ForEach(weeklyMileage) { week in
                        // Goal markers (behind the line) — only for explicit
                        // per-week goals; the default goal is intentionally not
                        // drawn as a diamond.
                        if let goal = weeklyGoalManager.getGoal(for: week.weekStartDate),
                           !settingsManager.hideGoalMarkersWhenMet || goal > week.distanceInKm {
                            PointMark(
                                x: .value("Week", week.weekStartDate),
                                y: .value("Goal", goal)
                            )
                            .foregroundStyle(settingsManager.goalDotColor)
                            .symbol(.diamond)
                        }

                        LineMark(
                            x: .value("Week", week.weekStartDate),
                            y: .value("Distance", week.distanceInKm),
                            series: .value("Type", "Actual")
                        )
                        .foregroundStyle(settingsManager.primaryColor)
                        .lineStyle(StrokeStyle(lineWidth: 3))

                        PointMark(
                            x: .value("Week", week.weekStartDate),
                            y: .value("Distance", week.distanceInKm)
                        )
                        .foregroundStyle(settingsManager.primaryColor)
                        .symbolSize(selectedWeek?.id == week.id ? 100 : 50)
                    }
                    
                    // Selection indicator
                    if let selectedWeek = selectedWeek {
                        RuleMark(x: .value("Selected", selectedWeek.weekStartDate))
                            .foregroundStyle(settingsManager.primaryColor.opacity(0.3))
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                    }
                }
                .chartXSelection(value: $selectedDate)
                .onChange(of: selectedWeek?.id) { oldValue, newValue in
                    if oldValue != nil && newValue != nil && oldValue != newValue {
                        let feedback = UIImpactFeedbackGenerator(style: .light)
                        feedback.impactOccurred()
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                        AxisTick()
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisValueLabel {
                            if let km = value.as(Double.self) {
                                Text("\(Int(km)) km")
                            }
                        }
                        AxisGridLine()
                    }
                }
                .chartYScale(domain: .automatic(includesZero: true))
                .frame(height: 100)
                
                // Selection info below the chart
                if let selectedWeek = selectedWeek {
                    WeekSelectionInfo(
                        week: selectedWeek,
                        weeklyGoalManager: weeklyGoalManager
                    )
                }
            }
        }
        .padding()
        .glowCard()
    }
}

// MARK: - Week Selection Info

private struct WeekSelectionInfo: View {
    let week: WeeklyMileage
    var weeklyGoalManager: WeeklyGoalManager

    private var weekGoal: Double? {
        weeklyGoalManager.effectiveGoal(for: week.weekStartDate)
    }

    private var goalAchieved: Bool {
        guard let goal = weekGoal else { return false }
        return week.distanceInKm >= goal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(week.weekRangeLabel)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text(String(format: "%.1f km", week.distanceInKm))
                    .font(.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)

                if let goal = weekGoal {
                    HStack(spacing: 4) {
                        Text("/ \(String(format: "%.1f", goal)) km")
                            .font(.body)
                            .foregroundStyle(.secondary)

                        Spacer()
                        if !goalAchieved {
                            let missingDistance = goal - week.distanceInKm
                            Text("-" + String(format: "%.1f", missingDistance) + " km")
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .insetPanel()
        .animation(.smooth(duration: 0.25), value: week.id)
    }
}

// MARK: - Goal Banner View

struct GoalBannerView: View {
    @Binding var selectedTab: AppTab
    let onDismiss: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "target")
                .font(.title2)
                .foregroundStyle(.tint)
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Set a Weekly Goal")
                    .font(.headline)
            }
            
            Spacer()
            
            Button {
                selectedTab = .goals
            } label: {
                Text("Set Goal")
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)

            Button {
                withAnimation {
                    onDismiss()
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding()
        .glowCard()
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

// MARK: - No Distance Hint

/// Shown when Health returned no distance. Refused read access looks the same
/// as having no workouts, so this only says where to check.
private struct NoDistanceHint: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "heart.text.square")
                .font(.title2)
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 4) {
                Text("No distance in the last 16 weeks")
                    .font(.headline)
                Text("If you expected to see workouts, check what kilog may read. In the Health app, open your profile, tap Apps under Privacy, then kilog.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .glowCard()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Health Access Prompt

private struct HealthAccessPrompt: View {
    var healthKitManager: HealthKitManager
    
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "heart.text.square.fill")
                .font(.system(size: 60))
                .foregroundStyle(.pink)
            
            Text("Health Access Required")
                .font(.title2)
                .bold()
            
            Text("To display your distances, we need access to your Health data.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            
            Button(action: {
                Task {
                    await healthKitManager.requestAuthorization()
                }
            }) {
                Text("Grant Access")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(healthKitManager.isRequestingAuthorization)
            if let error = healthKitManager.authorizationError {
                Text(error.localizedDescription)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(30)
    }
}

// MARK: - Stat Card

struct StatCard: View {
    let title: String
    let value: String
    
    var body: some View {
        VStack(alignment: .center, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
        }
        .frame(maxWidth: .infinity)
    }
}
