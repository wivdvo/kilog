//
//  ContentView.swift
//  kilog
//
//  Created by Willem van der Vorst on 08.04.26.
//

import SwiftUI
import Charts
import HealthKit
import Combine

// MARK: - Day Type Enum
enum DayType: String, CaseIterable {
    case normal
    case workout
    case long
    
    var color: Color {
        switch self {
        case .normal: return .green
        case .workout: return .red
        case .long: return .blue
        }
    }
    
    var displayName: String {
        switch self {
        case .normal: return "Normal Run"
        case .workout: return "Workout"
        case .long: return "Long Run"
        }
    }
}

// MARK: - Day Type Manager
@MainActor
class DayTypeManager: ObservableObject {
    @Published private(set) var dayTypes: [String: DayType] = [:]
    
    private let userDefaultsKey = "dayTypes"
    
    init() {
        loadFromUserDefaults()
    }
    
    func setDayType(for date: Date, type: DayType) {
        let key = dateKey(for: date)
        dayTypes[key] = type
        saveToUserDefaults()
    }
    
    func getDayType(for date: Date) -> DayType {
        let key = dateKey(for: date)
        return dayTypes[key] ?? .normal
    }
    
    private func dateKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    
    private func saveToUserDefaults() {
        let dict = dayTypes.mapValues { $0.rawValue }
        UserDefaults.standard.set(dict, forKey: userDefaultsKey)
    }
    
    private func loadFromUserDefaults() {
        guard let dict = UserDefaults.standard.dictionary(forKey: userDefaultsKey) as? [String: String] else {
            return
        }
        dayTypes = dict.compactMapValues { DayType(rawValue: $0) }
    }
}

// MARK: - Weekly Goal Manager
@MainActor
class WeeklyGoalManager: ObservableObject {
    @Published private(set) var weeklyGoals: [String: Double] = [:]
    @Published var raceDate: Date? {
        didSet {
            saveToUserDefaults()
        }
    }
    
    private let userDefaultsKey = "weeklyGoals"
    private let raceDateKey = "raceDate"
    
    init() {
        loadFromUserDefaults()
    }
    
    func setGoal(for date: Date, goal: Double?) {
        let key = weekKey(for: date)
        if let goal = goal, goal > 0 {
            weeklyGoals[key] = goal
        } else {
            weeklyGoals.removeValue(forKey: key)
        }
        saveToUserDefaults()
    }
    
    func getGoal(for date: Date) -> Double? {
        let key = weekKey(for: date)
        return weeklyGoals[key]
    }
    
    func daysUntilRace() -> Int? {
        guard let raceDate = raceDate else { return nil }
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        let startOfRaceDay = calendar.startOfDay(for: raceDate)
        let components = calendar.dateComponents([.day], from: startOfToday, to: startOfRaceDay)
        return components.day
    }
    
    private func weekKey(for date: Date) -> String {
        var calendar = Calendar.current
        calendar.firstWeekday = 2 // Monday
        
        guard let weekStart = calendar.dateInterval(of: .weekOfYear, for: date)?.start else {
            return ""
        }
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: weekStart)
    }
    
    private func saveToUserDefaults() {
        UserDefaults.standard.set(weeklyGoals, forKey: userDefaultsKey)
        if let raceDate = raceDate {
            UserDefaults.standard.set(raceDate, forKey: raceDateKey)
        } else {
            UserDefaults.standard.removeObject(forKey: raceDateKey)
        }
    }
    
    private func loadFromUserDefaults() {
        guard let dict = UserDefaults.standard.dictionary(forKey: userDefaultsKey) as? [String: Double] else {
            return
        }
        weeklyGoals = dict
        raceDate = UserDefaults.standard.object(forKey: raceDateKey) as? Date
    }
}

struct ContentView: View {
    @StateObject private var healthKitManager = HealthKitManager()
    @StateObject private var dayTypeManager = DayTypeManager()
    @StateObject private var weeklyGoalManager = WeeklyGoalManager()
    @State private var selectedDate: Date?
    @State private var previousSelectedWeekId: UUID?
    @AppStorage("hasClosedGoalBanner") private var hasClosedGoalBanner = false
    @AppStorage("lastCheckedWeek") private var lastCheckedWeek = ""
    
    private var currentWeek: WeeklyMileage? {
        // Find the week that contains today
        let today = Date()
        return healthKitManager.weeklyMileage.first { week in
            week.weekStartDate <= today && today < week.weekEndDate
        }
    }
    
    private var selectedWeek: WeeklyMileage? {
        // If user is hovering, show that week
        if let selectedDate = selectedDate {
            return healthKitManager.weeklyMileage.min(by: {
                abs($0.weekStartDate.timeIntervalSince(selectedDate)) < abs($1.weekStartDate.timeIntervalSince(selectedDate))
            })
        }
        // Otherwise, default to current week
        return currentWeek
    }
    
    private var currentWeekKey: String {
        guard let currentWeek = currentWeek else { return "" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: currentWeek.weekStartDate)
    }
    
    private var shouldShowGoalBanner: Bool {
        // Reset the banner if it's a new week
        if lastCheckedWeek != currentWeekKey {
            hasClosedGoalBanner = false
        }
        
        guard !hasClosedGoalBanner else { return false }
        guard let currentWeek = currentWeek else { return false }
        return weeklyGoalManager.getGoal(for: currentWeek.weekStartDate) == nil
    }
    
    private func raceCountdownText(days: Int) -> String {
        if days == 0 {
            return "Race Day!"
        } else if days == 1 {
            return "1 day"
        } else if days <= 14 {
            return "\(days) days"
        } else {
            let weeks = days / 7
            if weeks == 1 {
                return "1 week"
            } else {
                return "\(weeks) weeks"
            }
        }
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if healthKitManager.isAuthorized {
                        // Goal Setting Banner
                        if shouldShowGoalBanner {
                            GoalBannerView(
                                hasClosedGoalBanner: $hasClosedGoalBanner,
                                lastCheckedWeek: $lastCheckedWeek,
                                currentWeekKey: currentWeekKey,
                                weeklyMileage: healthKitManager.weeklyMileage,
                                goalManager: weeklyGoalManager
                            )
                        }
                        
                        // Weekly Mileage Chart
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Weekly Running Distance")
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
                                        // Add goal markers first (behind the line)
                                        if let goal = weeklyGoalManager.getGoal(for: week.weekStartDate) {
                                            PointMark(
                                                x: .value("Week", week.weekStartDate),
                                                y: .value("Goal", goal)
                                            )
                                            .foregroundStyle(.gray.opacity(0.5))
//                                            .symbolSize(40)
                                            .symbol(.diamond)
                                        }
                                        
                                        LineMark(
                                            x: .value("Week", week.weekStartDate),
                                            y: .value("Distance", week.distanceInKm)
                                        )
                                        .foregroundStyle(.black)
                                        
                                        // Add point marks for better interaction
                                        PointMark(
                                            x: .value("Week", week.weekStartDate),
                                            y: .value("Distance", week.distanceInKm)
                                        )
                                        .foregroundStyle(.black)
                                        .symbolSize(selectedWeek?.id == week.id ? 100 : 50)
                                    }
                                    
                                    // Selection indicator
                                    if let selectedWeek = selectedWeek {
                                        RuleMark(x: .value("Selected", selectedWeek.weekStartDate))
                                            .foregroundStyle(.black.opacity(0.3))
                                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                                    }
                                }
                                .chartXSelection(value: $selectedDate)
                                .onChange(of: selectedWeek?.id) { oldValue, newValue in
                                    // Trigger haptic feedback when switching weeks
                                    if oldValue != nil && newValue != nil && oldValue != newValue {
                                        let feedback = UIImpactFeedbackGenerator(style: .light)
                                        feedback.impactOccurred()
                                    }
                                }
                                .chartXAxis {
                                    AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                                        AxisGridLine()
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
                                .frame(height: 150)
                                
                                // Show selection info below the chart (defaults to current week)
                                if let selectedWeek = selectedWeek {
                                    let weekGoal = weeklyGoalManager.getGoal(for: selectedWeek.weekStartDate)
                                    let goalAchieved = weekGoal != nil && selectedWeek.distanceInKm >= weekGoal!
                                    
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(selectedWeek.weekRangeLabel)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        
                                        HStack(spacing: 8) {
                                            Text(String(format: "%.1f km", selectedWeek.distanceInKm))
                                                .font(.title3)
                                                .fontWeight(.semibold)
                                                .foregroundStyle(.black)
                                            
                                            if let goal = weekGoal {
                                                HStack(spacing: 4) {
                                                    Text("/ \(String(format: "%.1f", goal)) km")
                                                        .font(.title3)
                                                        .foregroundStyle(.secondary)
                                                    
                                                    if goalAchieved {
                                                        Image(systemName: "checkmark.circle.fill")
                                                            .foregroundStyle(.gray)
                                                            .font(.title3)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .animation(.smooth(duration: 0.25), value: selectedWeek.id)
                                }
                                

                            }
                        }
                        .padding()
                        .background(Color(.systemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(radius: 2)
                        
                        // Weekly Calendar View
                        WeeklyCalendarView(dailyMileage: healthKitManager.dailyMileage, dayTypeManager: dayTypeManager)
                            .padding()
                            .background(Color(.systemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .shadow(radius: 2)
                        
                    } else {
                        // Authorization prompt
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
                .padding()
            }
            .navigationTitle("kilog")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack {
                        Text("kilog")
                            .font(.headline)
                        
                        Spacer()
                        
                        if let days = weeklyGoalManager.daysUntilRace() {
                            Text(raceCountdownText(days: days))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        WeeklyGoalsView(
                            weeklyMileage: healthKitManager.weeklyMileage,
                            goalManager: weeklyGoalManager
                        )
                    } label: {
                        Label("Weekly Goals", systemImage: "target")
                    }
                }
            }
            .toolbarTitleDisplayMode(.inline)
            .task {
                // Only request if available to prevent crashes
                if HKHealthStore.isHealthDataAvailable() {
                    await healthKitManager.requestAuthorization()
                }
            }
        }
    }
}

// MARK: - Goal Banner View
struct GoalBannerView: View {
    @Binding var hasClosedGoalBanner: Bool
    @Binding var lastCheckedWeek: String
    let currentWeekKey: String
    let weeklyMileage: [WeeklyMileage]
    @ObservedObject var goalManager: WeeklyGoalManager
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "target")
                .font(.title2)
                .foregroundStyle(.blue)
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Set a Weekly Goal")
                    .font(.headline)
            }
            
            Spacer()
            
            NavigationLink {
                WeeklyGoalsView(
                    weeklyMileage: weeklyMileage,
                    goalManager: goalManager
                )
            } label: {
                Text("Set Goal")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.blue)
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
        .background(Color.blue.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.blue.opacity(0.3), lineWidth: 1)
        )
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

// Helper view for stat cards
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

// Weekly calendar view showing daily running distances
struct WeeklyCalendarView: View {
    let dailyMileage: [DailyMileage]
    @ObservedObject var dayTypeManager: DayTypeManager
    
    private let daysOfWeek = ["M", "T", "W", "T", "F", "S", "S"]
    private let numberOfWeeks = 16
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily Running Log")
                .font(.title2)
                .bold()
            
            if dailyMileage.isEmpty {
                Text("No running data available")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 40)
            } else {
                VStack(spacing: 0) {
                    // Header row with day names
                    HStack(spacing: 4) {
                        // Day columns
                        ForEach(daysOfWeek, id: \.self) { day in
                            Text(day)
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.bottom, 8)
                    
                    Divider()
                    
                    // Data rows (one per week)
                    ForEach(0..<numberOfWeeks, id: \.self) { weekOffset in
                        WeekRow(dailyMileage: dailyMileage, weekOffset: weekOffset, dayTypeManager: dayTypeManager)
                    }
                }
            }
        }
    }
}

// Individual week row
struct WeekRow: View {
    let dailyMileage: [DailyMileage]
    let weekOffset: Int
    @ObservedObject var dayTypeManager: DayTypeManager
    
    private var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        return cal
    }
    
    private var weekData: [DailyMileage] {
        dailyMileage.filter { $0.weekOffset == weekOffset }
    }
    
    private var weekLabel: String {
        if weekOffset == 0 {
            return "This week"
        } else if weekOffset == 1 {
            return "Last week"
        } else {
            // Get the Monday of this week
            if let firstDay = weekData.first(where: { $0.dayOfWeek == 0 }) {
                let formatter = DateFormatter()
                formatter.dateFormat = "MMM d"
                return formatter.string(from: firstDay.date)
            }
            return "\(weekOffset) weeks ago"
        }
    }
    
    var body: some View {
        VStack(spacing: 4) {
            // Week label above the row
            Text(weekLabel)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            // Day cells
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { dayIndex in
                    if let dayData = weekData.first(where: { $0.dayOfWeek == dayIndex }) {
                        DayCell(distance: dayData.distanceInKm, date: dayData.date, dayTypeManager: dayTypeManager)
                            .frame(maxWidth: .infinity)
                    } else {
                        // Empty cell for days without data
                        Color(.systemGray6)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// Individual day cell
struct DayCell: View {
    let distance: Double
    let date: Date
    @ObservedObject var dayTypeManager: DayTypeManager
    
    private var isToday: Bool {
        Calendar.current.isDateInToday(date)
    }
    
    private var isFuture: Bool {
        date > Date()
    }
    
    private var dayType: DayType {
        dayTypeManager.getDayType(for: date)
    }
    
    // Calculate the size based on distance (scales from 26 to 46 points to fit text)
    private var shapeSize: CGFloat {
        if distance == 0 || isFuture {
            return 0
        }
        let minSize: CGFloat = 26
        let maxSize: CGFloat = 46
        let normalizedDistance = min(distance / 20.0, 1.0) // Cap at 20km for max size
        return minSize + (maxSize - minSize) * normalizedDistance
    }
    
    // Format distance for display
    private var distanceText: String {
        if distance >= 10 {
            return String(format: "%.0f", distance)
        } else {
            return String(format: "%.1f", distance)
        }
    }
    
    var body: some View {
        ZStack {
            // Shape based on day type with distance text
            if distance > 0 && !isFuture {
                ZStack {
                    // Background shape
                    Group {
                        switch dayType {
                        case .normal:
                            Circle()
                                .fill(dayType.color)
                                .frame(width: shapeSize, height: shapeSize)
                        case .workout:
                            Hexagon()
                                .fill(dayType.color)
                                .frame(width: shapeSize, height: shapeSize)
                        case .long:
                            RoundedRectangle(cornerRadius: 4)
                                .fill(dayType.color)
                                .frame(width: shapeSize, height: shapeSize)
                        }
                    }
                    
                    // Distance text
                    Text(distanceText)
                        .font(.system(size: distance >= 10 ? 9 : 8, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
                }
                .transition(.scale.combined(with: .opacity))
            } else if distance == 0 && !isFuture {
                // Show a small dot for zero distance days (rest days)
                Circle()
                    .fill(Color(.systemGray4))
                    .frame(width: 4, height: 4)
            }
        }
        .frame(height: 44)
        .contextMenu {
            if !isFuture {
                ForEach(DayType.allCases, id: \.self) { type in
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                            dayTypeManager.setDayType(for: date, type: type)
                        }
                    } label: {
                        Label(type.displayName, systemImage: symbolName(for: type))
                    }
                }
            }
        } preview: {
            // Empty preview to enable faster context menu
            EmptyView()
        }
    }
    
    // Helper to get SF Symbol name for each type
    private func symbolName(for type: DayType) -> String {
        switch type {
        case .normal:
            return "circle.fill"
        case .workout:
            return "hexagon.fill"
        case .long:
            return "square.fill"
        }
    }
}

// Hexagon shape for workout days
struct Hexagon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        
        let width = rect.width
        let height = rect.height
        let centerX = rect.midX
        let centerY = rect.midY
        
        // Calculate hexagon points (flat top hexagon)
        let radius = min(width, height) / 2
        
        // Start from top-right and go clockwise
        for i in 0..<6 {
            let angle = CGFloat(i) * .pi / 3 - .pi / 2 // Start from top
            let x = centerX + radius * cos(angle)
            let y = centerY + radius * sin(angle)
            
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        
        path.closeSubpath()
        return path
    }
}

// MARK: - Weekly Goals View
struct WeeklyGoalsView: View {
    let weeklyMileage: [WeeklyMileage]
    @ObservedObject var goalManager: WeeklyGoalManager
    
    @State private var editingGoals: [String: String] = [:]
    @State private var showingRaceDatePicker = false
    @State private var allWeeksForGoalSetting: [WeeklyMileage] = []
    @FocusState private var focusedField: String?
    @Environment(\.dismiss) private var dismiss
    
    private var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        return cal
    }
    
    private func weekKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    
    // Save all pending edits
    private func saveAllPendingEdits() {
        for (weekKey, text) in editingGoals {
            // Find the week by matching the key (check both actual weeks and next week)
            let allWeeks = allWeeksForGoalSetting
            if let week = allWeeks.first(where: { 
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd"
                return formatter.string(from: $0.weekStartDate) == weekKey
            }) {
                if text.isEmpty {
                    goalManager.setGoal(for: week.weekStartDate, goal: nil)
                } else if let goalValue = Double(text), goalValue > 0 {
                    goalManager.setGoal(for: week.weekStartDate, goal: goalValue)
                }
            }
        }
        editingGoals.removeAll()
    }
    
    var body: some View {
        List {
            // Race Date Section
            Section {
                if let raceDate = goalManager.raceDate {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Race Date")
                                .font(.body)
                            Text(raceDate, style: .date)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let days = goalManager.daysUntilRace() {
                                Text(days == 0 ? "Today!" : days == 1 ? "Tomorrow" : "\(days) days to go")
                                    .font(.caption)
                                    .foregroundStyle(.blue)
                            }
                        }
                        
                        Spacer()
                        
                        Button(role: .destructive) {
                            goalManager.raceDate = nil
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Button {
                        showingRaceDatePicker = true
                    } label: {
                        Label("Add Race Date", systemImage: "flag.fill")
                    }
                }
            } header: {
                Text("Upcoming Race")
            }
            
            Section {
                Text("Set weekly distance goals for each week. Goals will appear as gray diamonds on your mileage chart.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            
            Section {
                ForEach(allWeeksForGoalSetting.reversed()) { week in
                    WeekGoalRow(
                        week: week,
                        goalManager: goalManager,
                        editingGoals: $editingGoals,
                        focusedField: $focusedField,
                        isNextWeek: week.weekStartDate > Date()
                    )
                }
            } header: {
                HStack {
                    Text("Week")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Goal (km)")
                        .frame(width: 100, alignment: .trailing)
                }
            }
        }
        .navigationTitle("Weekly Goals")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    focusedField = nil // Dismiss keyboard
                    saveAllPendingEdits()
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $showingRaceDatePicker) {
            RaceDatePickerView(goalManager: goalManager, isPresented: $showingRaceDatePicker)
        }
        .onAppear {
            setupWeeks()
        }
    }
    
    // Generate the weeks list once when view appears
    private func setupWeeks() {
        var weeks = weeklyMileage
        
        // Generate next week's data
        if let lastWeek = weeklyMileage.last {
            var cal = Calendar.current
            cal.firstWeekday = 2 // Monday
            
            if let nextWeekStart = cal.date(byAdding: .weekOfYear, value: 1, to: lastWeek.weekStartDate),
               let nextWeekEnd = cal.date(byAdding: .day, value: 7, to: nextWeekStart) {
                let nextWeek = WeeklyMileage(
                    weekStartDate: nextWeekStart,
                    weekEndDate: nextWeekEnd,
                    distanceInKm: 0
                )
                weeks.append(nextWeek)
            }
        }
        
        allWeeksForGoalSetting = weeks
    }
}

// MARK: - Race Date Picker View
struct RaceDatePickerView: View {
    @ObservedObject var goalManager: WeeklyGoalManager
    @Binding var isPresented: Bool
    @State private var selectedDate = Date()
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
//                Text("Select your race date")
//                    .font(.headline)
//                    .padding(.top)
                
                DatePicker("Race Date", selection: $selectedDate, in: Date()..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding()
                
                Spacer()
            }
            .navigationTitle("Race Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        goalManager.raceDate = selectedDate
                        isPresented = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// Individual row for setting a week's goal
struct WeekGoalRow: View {
    let week: WeeklyMileage
    @ObservedObject var goalManager: WeeklyGoalManager
    @Binding var editingGoals: [String: String]
    var focusedField: FocusState<String?>.Binding
    var isNextWeek: Bool = false
    
    private var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        return cal
    }
    
    private var weekKey: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: week.weekStartDate)
    }
    
    private var currentGoal: Double? {
        goalManager.getGoal(for: week.weekStartDate)
    }
    
    private var goalText: Binding<String> {
        Binding(
            get: {
                if let editing = editingGoals[weekKey] {
                    return editing
                }
                if let goal = currentGoal {
                    return String(format: "%.1f", goal)
                }
                return ""
            },
            set: { newValue in
                editingGoals[weekKey] = newValue
            }
        )
    }
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(week.weekRangeLabel)
                        .font(.body)
                    
                    if isNextWeek {
                        Text("Next Week")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.blue)
                            .clipShape(Capsule())
                    }
                }
                
                if !isNextWeek {
                    Text(String(format: "Actual: %.1f km", week.distanceInKm))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not started yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            TextField("Goal", text: goalText)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(width: 100)
                .focused(focusedField, equals: weekKey)
                .onChange(of: focusedField.wrappedValue) { oldValue, newValue in
                    // When focus leaves this field, save the goal
                    if oldValue == weekKey && newValue != weekKey {
                        saveGoal()
                    }
                }
                .onSubmit {
                    saveGoal()
                }
        }
    }
    
    private func saveGoal() {
        guard let text = editingGoals[weekKey] else { return }
        
        if text.isEmpty {
            goalManager.setGoal(for: week.weekStartDate, goal: nil)
        } else if let goalValue = Double(text), goalValue > 0 {
            goalManager.setGoal(for: week.weekStartDate, goal: goalValue)
        }
        
        editingGoals.removeValue(forKey: weekKey)
    }
}

#Preview {
    ContentView()
}

