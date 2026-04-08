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

struct ContentView: View {
    @StateObject private var healthKitManager = HealthKitManager()
    @StateObject private var dayTypeManager = DayTypeManager()
    @State private var selectedDate: Date?
    
    private var selectedWeek: WeeklyMileage? {
        guard let selectedDate = selectedDate else { return nil }
        return healthKitManager.weeklyMileage.min(by: {
            abs($0.weekStartDate.timeIntervalSince(selectedDate)) < abs($1.weekStartDate.timeIntervalSince(selectedDate))
        })
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if healthKitManager.isAuthorized {
                        // Weekly Mileage Chart
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Weekly Running Mileage")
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
                                        LineMark(
                                            x: .value("Week", week.weekStartDate),
                                            y: .value("Distance", week.distanceInKm)
                                        )
                                        .foregroundStyle(.blue)
                                        .interpolationMethod(.catmullRom)
                                        
                                        AreaMark(
                                            x: .value("Week", week.weekStartDate),
                                            y: .value("Distance", week.distanceInKm)
                                        )
                                        .foregroundStyle(.blue.opacity(0.2))
                                        .interpolationMethod(.catmullRom)
                                        
                                        // Add point marks for better interaction
                                        PointMark(
                                            x: .value("Week", week.weekStartDate),
                                            y: .value("Distance", week.distanceInKm)
                                        )
                                        .foregroundStyle(.blue)
                                        .symbolSize(selectedWeek?.id == week.id ? 100 : 50)
                                    }
                                    
                                    // Selection indicator
                                    if let selectedWeek = selectedWeek {
                                        RuleMark(x: .value("Selected", selectedWeek.weekStartDate))
                                            .foregroundStyle(.blue.opacity(0.3))
                                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                                    }
                                }
                                .chartXSelection(value: $selectedDate)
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
                                .frame(height: 200)
                                
                                // Show selection info below the chart instead of as annotation
                                if let selectedWeek = selectedWeek {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(selectedWeek.weekRangeLabel)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(String(format: "%.1f km", selectedWeek.distanceInKm))
                                            .font(.title3)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(.blue)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                                }
                                
                                // Summary statistics
                                if let totalDistance = healthKitManager.weeklyMileage.map({ $0.distanceInKm }).reduce(0, +) as Double?,
                                   let avgDistance = (totalDistance / Double(healthKitManager.weeklyMileage.count)) as Double?,
                                   let maxWeek = healthKitManager.weeklyMileage.max(by: { $0.distanceInKm < $1.distanceInKm }) {
                                    
                                    HStack(spacing: 20) {
                                        StatCard(title: "Total", value: String(format: "%.1f", totalDistance))
                                        StatCard(title: "Average", value: String(format: "%.1f", avgDistance))
                                        StatCard(title: "Best Week", value: String(format: "%.1f", maxWeek.distanceInKm))
                                    }
                                    .frame(maxWidth: .infinity)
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
            .task {
                // Only request if available to prevent crashes
                if HKHealthStore.isHealthDataAvailable() {
                    await healthKitManager.requestAuthorization()
                }
            }
        }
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
    private let numberOfWeeks = 8
    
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
    
    // Calculate the size based on distance (scales from 24 to 40 points to fit text)
    private var shapeSize: CGFloat {
        if distance == 0 || isFuture {
            return 0
        }
        let minSize: CGFloat = 24
        let maxSize: CGFloat = 40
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

#Preview {
    ContentView()
}
