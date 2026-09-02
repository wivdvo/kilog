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
    @Binding var selectedTab: Int
    @State private var selectedDate: Date?
    @State private var previousSelectedWeekId: UUID?
    @AppStorage("hasClosedGoalBanner") private var hasClosedGoalBanner = false
    @AppStorage("lastCheckedWeek") private var lastCheckedWeek = ""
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
    // hiking and mostly-walking days; cycling flags mostly-indoor days with the
    // same orange circle used for hikes.
    private var autoTypes: [Date: DayType] {
        var map: [Date: DayType] = [:]
        switch activity {
        case .run:
            for date in healthKitManager.autoHikeDates { map[date] = .hike }
            for date in healthKitManager.autoWalkDates { map[date] = .walk }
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
    
    private var selectedWeek: WeeklyMileage? {
        if let selectedDate = selectedDate {
            return displayedWeeklyMileage.min(by: {
                abs($0.weekStartDate.timeIntervalSince(selectedDate)) < abs($1.weekStartDate.timeIntervalSince(selectedDate))
            })
        }
        return currentWeek
    }
    
    private var currentWeekKey: String {
        guard let currentWeek = currentWeek else { return "" }
        return currentWeekKeyFormatter.string(from: currentWeek.weekStartDate)
    }
    
    private var isSunday: Bool {
        Calendar.current.component(.weekday, from: Date()) == 1
    }

    private var shouldShowGoalBanner: Bool {
        guard let currentWeek = currentWeek else { return false }
        let hasNoGoal = goalManager.getGoal(for: currentWeek.weekStartDate) == nil

        // Re-show banner on Sunday even if previously dismissed
        if hasClosedGoalBanner && isSunday && hasNoGoal {
            return true
        }

        guard !hasClosedGoalBanner else { return false }
        return hasNoGoal
    }
    
    // MARK: Helpers
    
    private func raceCountdownText(days: Int) -> String {
        if days == 0 {
            return "Race Day!"
        } else if days == 1 {
            return "1 day"
        } else if days <= 14 {
            return "\(days) days"
        } else {
            let weeks = days / 7
            return weeks == 1 ? "1 week" : "\(weeks) weeks"
        }
    }
    
    // MARK: Body
    
    var body: some View {
        NavigationStack {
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
                            Text(raceCountdownText(days: raceManager.daysUntil(race)))
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if healthKitManager.isAuthorized {
                        // Goal Setting Banner
                        if shouldShowGoalBanner {
                            GoalBannerView(
                                hasClosedGoalBanner: $hasClosedGoalBanner,
                                lastCheckedWeek: $lastCheckedWeek,
                                selectedTab: $selectedTab,
                                currentWeekKey: currentWeekKey
                            )
                        }
                        
                        // Weekly Mileage Chart
                        WeeklyDistanceChart(
                            weeklyMileage: displayedWeeklyMileage,
                            weeklyGoalManager: goalManager,
                            settingsManager: settingsManager,
                            selectedDate: $selectedDate,
                            selectedWeek: selectedWeek
                        )

                        // Daily Distance View
                        DailyDistanceView(
                            dailyMileage: displayedDailyMileage,
                            dayTypeManager: dayTypeManager,
                            settingsManager: settingsManager,
                            activity: activity,
                            autoTypes: autoTypes
                        )
                        .padding()
                        .background(Color(white: 0.18))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        HealthAccessPrompt(healthKitManager: healthKitManager)
                    }
                }
                .padding()
            }
            .background(Color(white: 0.12))
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .task {
                if HKHealthStore.isHealthDataAvailable() {
                    await healthKitManager.requestAuthorization()
                    weeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.weeklyMileage)
                    cyclingWeeklyGoalManager.assessCompletedWeeks(weeklyMileage: healthKitManager.cyclingWeeklyMileage)
                }
            }
            // Re-show the banner when a new week begins (a week the user hasn't
            // already dismissed the banner for). Runs on appear and on each week
            // change — not during body evaluation, where mutating state is unsafe.
            .onChange(of: currentWeekKey, initial: true) { _, newKey in
                if lastCheckedWeek != newKey {
                    hasClosedGoalBanner = false
                }
            }
        }
    }
}

// MARK: - Weekly Distance Chart

private struct WeeklyDistanceChart: View {
    let weeklyMileage: [WeeklyMileage]
    var weeklyGoalManager: WeeklyGoalManager
    var settingsManager: SettingsManager
    @Binding var selectedDate: Date?
    let selectedWeek: WeeklyMileage?

    /// Distance of the week immediately before `week` in the chronological
    /// series, used to show week-over-week change. `nil` for the earliest week.
    private func previousWeekDistance(before week: WeeklyMileage) -> Double? {
        guard let idx = weeklyMileage.firstIndex(where: { $0.id == week.id }), idx > 0 else {
            return nil
        }
        return weeklyMileage[idx - 1].distanceInKm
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
                        previousWeekDistance: previousWeekDistance(before: selectedWeek),
                        weeklyGoalManager: weeklyGoalManager
                    )
                }
            }
        }
        .padding()
        .background(Color(white: 0.18))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Week Selection Info

private struct WeekSelectionInfo: View {
    let week: WeeklyMileage
    let previousWeekDistance: Double?
    var weeklyGoalManager: WeeklyGoalManager

    private var weekGoal: Double? {
        weeklyGoalManager.effectiveGoal(for: week.weekStartDate)
    }

    private var goalAchieved: Bool {
        guard let goal = weekGoal else { return false }
        return week.distanceInKm >= goal
    }

    /// Percent change in distance versus the previous week. `nil` when there's
    /// no prior week or it had zero distance (can't form a percentage).
    private var weekOverWeekChange: Double? {
        guard let prev = previousWeekDistance, prev > 0 else { return nil }
        return (week.distanceInKm - prev) / prev * 100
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

                        // Week-over-week change: arrow up-right when distance rose
                        // versus last week, down-right when it fell, with the
                        // percentage behind it.
                        if let change = weekOverWeekChange {
                            Image(systemName: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                                .font(.body)
                                .foregroundStyle(.secondary)
                            Text(String(format: "%.0f%%", abs(change)))
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }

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
        .background(Color(white: 0.22))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .animation(.smooth(duration: 0.25), value: week.id)
    }
}

// MARK: - Goal Banner View

struct GoalBannerView: View {
    @Binding var hasClosedGoalBanner: Bool
    @Binding var lastCheckedWeek: String
    @Binding var selectedTab: Int
    let currentWeekKey: String
    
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
                selectedTab = 1
            } label: {
                Text("Set Goal")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.tint)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            
            Button {
                withAnimation {
                    hasClosedGoalBanner = true
                    lastCheckedWeek = currentWeekKey
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(.tint.opacity(0.3), lineWidth: 1)
        )
        .transition(.move(edge: .top).combined(with: .opacity))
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
            
            Text("To display your running mileage, we need access to your Health data.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            
            Button(action: {
                Task {
                    await healthKitManager.requestAuthorization()
                }
            }) {
                Text("Grant Access")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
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
