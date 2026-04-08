//
//  ContentView.swift
//  kilog
//
//  Created by Willem van der Vorst on 08.04.26.
//

import SwiftUI
import Charts
import HealthKit

struct ContentView: View {
    @StateObject private var healthKitManager = HealthKitManager()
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
                                    AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { value in
                                        if let date = value.as(Date.self) {
                                            AxisValueLabel {
                                                Text(date, format: .dateTime.month(.abbreviated).day())
                                            }
                                            AxisGridLine()
                                        }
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
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Week of \(selectedWeek.weekLabel)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text(String(format: "%.1f km", selectedWeek.distanceInKm))
                                                .font(.title3)
                                                .fontWeight(.semibold)
                                                .foregroundStyle(.blue)
                                        }
                                        Spacer()
                                        Button("Clear") {
                                            selectedDate = nil
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.blue)
                                    }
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
                                        StatCard(title: "Total", value: String(format: "%.1f km", totalDistance))
                                        StatCard(title: "Average", value: String(format: "%.1f km", avgDistance))
                                        StatCard(title: "Best Week", value: String(format: "%.1f km", maxWeek.distanceInKm))
                                    }
                                }
                            }
                        }
                        .padding()
                        .background(Color(.systemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(radius: 2)
                        
                        // Weekly Calendar View
                        WeeklyCalendarView(dailyMileage: healthKitManager.dailyMileage)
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
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// Weekly calendar view showing daily running distances
struct WeeklyCalendarView: View {
    let dailyMileage: [DailyMileage]
    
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
                        WeekRow(dailyMileage: dailyMileage, weekOffset: weekOffset)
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
                        DayCell(distance: dayData.distanceInKm, date: dayData.date)
                            .frame(maxWidth: .infinity)
                    } else {
                        // Empty cell
                        Text("-")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Color(.systemGray6))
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
    
    private var isToday: Bool {
        Calendar.current.isDateInToday(date)
    }
    
    private var isFuture: Bool {
        date > Date()
    }
    
    private var backgroundColor: Color {
        if isFuture {
            return Color(.systemGray6)
        } else if isToday {
            return Color.blue.opacity(0.1)
        } else if distance > 0 {
            // Color intensity based on distance
            let intensity = min(distance / 20.0, 1.0) // Cap at 20km for max intensity
            return Color.green.opacity(0.2 + intensity * 0.6)
        } else {
            return Color(.systemGray6)
        }
    }
    
    private var textColor: Color {
        if isFuture {
            return Color(.tertiaryLabel)
        } else if distance > 0 {
            return Color.primary
        } else {
            return Color(.secondaryLabel)
        }
    }
    
    var body: some View {
        VStack(spacing: 2) {
            if isFuture {
                Text("-")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else if distance > 0 {
                Text(String(format: "%.1f", distance))
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundStyle(textColor)
            } else {
                Text("0")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(height: 44)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(isToday ? Color.blue : Color.clear, lineWidth: 2)
        )
    }
}

#Preview {
    ContentView()
}
