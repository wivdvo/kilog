//
//  HomeView.swift
//  kilog
//

import SwiftUI
import Charts
import HealthKit

// MARK: - Home View

struct HomeView: View {
    @ObservedObject var healthKitManager: HealthKitManager
    @ObservedObject var dayTypeManager: DayTypeManager
    @ObservedObject var weeklyGoalManager: WeeklyGoalManager
    @ObservedObject var settingsManager: SettingsManager
    @ObservedObject var raceManager: RaceManager
    @Binding var selectedTab: Int
    @State private var selectedDate: Date?
    @State private var previousSelectedWeekId: UUID?
    @AppStorage("hasClosedGoalBanner") private var hasClosedGoalBanner = false
    @AppStorage("lastCheckedWeek") private var lastCheckedWeek = ""
    
    // MARK: Computed Properties
    
    private var currentWeek: WeeklyMileage? {
        let today = Date()
        return healthKitManager.weeklyMileage.first { week in
            week.weekStartDate <= today && today < week.weekEndDate
        }
    }
    
    private var selectedWeek: WeeklyMileage? {
        if let selectedDate = selectedDate {
            return healthKitManager.weeklyMileage.min(by: {
                abs($0.weekStartDate.timeIntervalSince(selectedDate)) < abs($1.weekStartDate.timeIntervalSince(selectedDate))
            })
        }
        return currentWeek
    }
    
    private var currentWeekKey: String {
        guard let currentWeek = currentWeek else { return "" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: currentWeek.weekStartDate)
    }
    
    private var isSunday: Bool {
        Calendar.current.component(.weekday, from: Date()) == 1
    }

    private var shouldShowGoalBanner: Bool {
        if lastCheckedWeek != currentWeekKey {
            hasClosedGoalBanner = false
        }

        guard let currentWeek = currentWeek else { return false }
        let hasNoGoal = weeklyGoalManager.getGoal(for: currentWeek.weekStartDate) == nil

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
                    if settingsManager.useLargeTitle {
                        HStack(alignment: .firstTextBaseline) {
                            Text("kilog")
                                .font(.largeTitle)
                                .bold()
                            Spacer()
                            if let race = raceManager.soonestUpcomingRace {
                                Text(raceCountdownText(days: raceManager.daysUntil(race)))
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            }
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
                            healthKitManager: healthKitManager,
                            weeklyGoalManager: weeklyGoalManager,
                            settingsManager: settingsManager,
                            selectedDate: $selectedDate,
                            selectedWeek: selectedWeek
                        )
                        
                        // Daily Distance View
                        DailyDistanceView(
                            dailyMileage: healthKitManager.dailyMileage,
                            dayTypeManager: dayTypeManager,
                            settingsManager: settingsManager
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
            .navigationTitle(settingsManager.useLargeTitle ? "" : "kilog")
            .toolbar {
                if !settingsManager.useLargeTitle {
                    ToolbarItem(placement: .principal) {
                        if let race = raceManager.soonestUpcomingRace {
                            HStack {
                                Text("kilog")
                                    .font(.headline)

                                Spacer()

                                Text(raceCountdownText(days: raceManager.daysUntil(race)))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text("kilog")
                                .font(.headline)
                        }
                    }
                }
            }
            .toolbarTitleDisplayMode(.inline)
            .task {
                if HKHealthStore.isHealthDataAvailable() {
                    await healthKitManager.requestAuthorization()
                }
            }
        }
    }
}

// MARK: - Weekly Distance Chart

private struct WeeklyDistanceChart: View {
    @ObservedObject var healthKitManager: HealthKitManager
    @ObservedObject var weeklyGoalManager: WeeklyGoalManager
    @ObservedObject var settingsManager: SettingsManager
    @Binding var selectedDate: Date?
    let selectedWeek: WeeklyMileage?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Weekly Distance")
                .font(.title2)
                .bold()
            
            if healthKitManager.weeklyMileage.isEmpty {
                Text("No running data available")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 40)
            } else {
                Chart {
                    ForEach(healthKitManager.weeklyMileage) { week in
                        // Goal markers (behind the line)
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
        .background(Color(white: 0.18))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Week Selection Info

private struct WeekSelectionInfo: View {
    let week: WeeklyMileage
    @ObservedObject var weeklyGoalManager: WeeklyGoalManager
    
    private var weekGoal: Double? {
        weeklyGoalManager.getGoal(for: week.weekStartDate)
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
                    .font(.title3)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                
                if let goal = weekGoal {
                    HStack(spacing: 4) {
                        Text("/ \(String(format: "%.1f", goal)) km")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        
                        if goalAchieved {
                            Image(systemName: "checkmark.circle")
                                .foregroundStyle(.gray)
                                .font(.title3)
                        }
                        Spacer()
                        if !goalAchieved {
                            let missingDistance = goal - week.distanceInKm
                            Text("-" + String(format: "%.1f", missingDistance) + " km")
                                .font(.title3)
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
    @ObservedObject var healthKitManager: HealthKitManager
    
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
