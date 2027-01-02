//
//  DailyDistanceView.swift
//  kilog
//

import SwiftUI

// MARK: - Daily Distance View

struct DailyDistanceView: View {
    let dailyMileage: [DailyMileage]
    var dayTypeManager: DayTypeManager
    var settingsManager: SettingsManager
    var activity: ActivityMode = .run
    // Auto-detected type per day (e.g. mostly-hiking → .hike, mostly-walking →
    // .walk). A user's explicit choice always overrides these.
    let autoTypes: [Date: DayType]
    // Days with a gym session, which adds no distance.
    var gymDays: Set<Date> = []

    private let daysOfWeek = ["M", "T", "W", "T", "F", "S", "S"]
    private let numberOfWeeks = 16

    /// The type to display for a day: an explicit user choice always wins,
    /// otherwise fall back to any auto-detected type for that day.
    private func resolvedType(for date: Date) -> DayType {
        if let manual = dayTypeManager.manualDayType(for: date, activity: activity) { return manual }
        return autoTypes[date] ?? .normal
    }

    private var distanceScaling: (globalMin: Double, maxByType: [DayType: Double]) {
        var globalMin = Double.greatestFiniteMagnitude
        var maxByType: [DayType: Double] = [:]
        for day in dailyMileage where day.distanceInKm > 0 {
            let type = resolvedType(for: day.date)
            if type == .race { continue }
            globalMin = min(globalMin, day.distanceInKm)
            maxByType[type] = max(maxByType[type] ?? 0, day.distanceInKm)
        }
        guard globalMin < .greatestFiniteMagnitude else { return (0, [:]) }
        for key in maxByType.keys {
            maxByType[key] = max(maxByType[key]!, globalMin + 0.1)
        }
        return (globalMin, maxByType)
    }

    // Pre-group daily mileage by week offset
    private var mileageByWeek: [Int: [DailyMileage]] {
        Dictionary(grouping: dailyMileage, by: \.weekOffset)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily Distance")
                .font(.title2)
                .bold()

            if dailyMileage.isEmpty {
                Text("No data available")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 40)
            } else {
                let scaling = distanceScaling
                let grouped = mileageByWeek
                let normalColor = settingsManager.primaryColor
                let workoutCol = settingsManager.workoutColor
                let hikeCol = settingsManager.hikeColor

                VStack(spacing: 0) {
                    // Header row with day names
                    HStack(spacing: 4) {
                        ForEach(Array(daysOfWeek.enumerated()), id: \.offset) { _, day in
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
                        WeekRow(
                            weekData: grouped[weekOffset] ?? [],
                            weekOffset: weekOffset,
                            dayTypeManager: dayTypeManager,
                            activity: activity,
                            autoTypes: autoTypes,
                            gymDays: gymDays,
                            distanceScaling: scaling,
                            primaryColor: normalColor,
                            workoutColor: workoutCol,
                            hikeColor: hikeCol
                        )
                    }
                }
            }
        }
    }
}

// MARK: - Week Row

private let weekLabelFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MMM d"
    return f
}()

struct WeekRow: View {
    let weekData: [DailyMileage]
    let weekOffset: Int
    var dayTypeManager: DayTypeManager
    var activity: ActivityMode = .run
    let autoTypes: [Date: DayType]
    let gymDays: Set<Date>
    let distanceScaling: (globalMin: Double, maxByType: [DayType: Double])
    let primaryColor: Color
    let workoutColor: Color
    let hikeColor: Color
    
    private var weekLabel: String {
        if weekOffset == 0 {
            return "This week"
        } else if weekOffset == 1 {
            return "Last week"
        } else {
            if let firstDay = weekData.first(where: { $0.dayOfWeek == 0 }) {
                return weekLabelFormatter.string(from: firstDay.date)
            }
            return "\(weekOffset) weeks ago"
        }
    }

    /// The type to display for a day: an explicit user choice always wins,
    /// otherwise days that were mostly hiking are auto-classified as hikes.
    private func resolvedType(for date: Date) -> DayType {
        if let manual = dayTypeManager.manualDayType(for: date, activity: activity) { return manual }
        return autoTypes[date] ?? .normal
    }

    private func color(for dayType: DayType) -> Color {
        switch dayType {
        case .normal:  return primaryColor   // green
        case .trail:   return primaryColor   // green
        case .walk:    return hikeColor       // orange
        case .hike:    return hikeColor       // orange
        case .workout: return workoutColor    // purple
        case .race:    return workoutColor    // purple
        }
    }
    
    var body: some View {
        VStack(spacing: 4) {
            // Week label
            Text(weekLabel)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            // Day cells
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { dayIndex in
                    if let dayData = weekData.first(where: { $0.dayOfWeek == dayIndex }) {
                        let type = resolvedType(for: dayData.date)
                        DayCell(
                            distance: dayData.distanceInKm,
                            date: dayData.date,
                            dayType: type,
                            isGym: gymDays.contains(dayData.date),
                            distanceRange: type == .race ? nil : distanceScaling.maxByType[type].map { (min: distanceScaling.globalMin, max: $0) },
                            activity: activity,
                            dayColor: color(for: type),
                            colorForType: color(for:),
                            onSetDayType: { newType in
                                dayTypeManager.setDayType(for: dayData.date, type: newType, activity: activity)
                            }
                        )
                        .frame(maxWidth: .infinity)
                    } else {
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Gym Badge

/// Marks a day that has a gym session next to its distance: in the app's color
/// when done, gray when only planned.
struct GymBadge: View {
    let done: Bool

    var body: some View {
        Image(systemName: "dumbbell.fill")
            .font(.system(size: 8))
            .foregroundStyle(.white)
            .padding(3)
            .background(done ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.systemGray)), in: .circle)
            // Sets it apart from a shape of the same color.
            .background { Circle().fill(.black).padding(-1.5) }
            .accessibilityLabel("Gym")
    }
}

// MARK: - Day Cell

struct DayCell: View {
    let distance: Double
    let date: Date
    let dayType: DayType
    let isGym: Bool
    let distanceRange: (min: Double, max: Double)?
    var activity: ActivityMode = .run
    let dayColor: Color
    let colorForType: (DayType) -> Color
    let onSetDayType: (DayType) -> Void

    // The assignable types for the long-press menu. Hikes and walks are
    // auto-detected only, so they're never offered. Trail is running-specific,
    // so it's hidden in the cycling view.
    private var availableTypes: [DayType] {
        DayType.allCases.filter { type in
            if type == .hike || type == .walk { return false }
            if type == .trail && activity == .bike { return false }
            return true
        }
    }

    private let shapeSize: CGFloat = 42

    // MARK: Computed Properties

    private var isFuture: Bool {
        date > Date()
    }

    private var colorIntensity: Double {
        guard let distanceRange else { return 1.0 }
        let range = distanceRange.max - distanceRange.min
        let normalizedDistance = (distance - distanceRange.min) / range
        return 0.25 + 0.75 * min(max(normalizedDistance, 0.0), 1.0)
    }

    private var shapeColor: Color {
        dayColor.opacity(colorIntensity)
    }

    private var distanceText: String {
        if distance >= 10 {
            return String(format: "%.0f", distance)
        } else {
            return String(format: "%.1f", distance)
        }
    }

    // MARK: Body

    var body: some View {
        ZStack {
            if isFuture {
                Color.clear
            } else if distance > 0 {
                ZStack {
                    // Background shape
                    Group {
                        switch dayType {
                        case .normal, .walk, .workout:
                            RoundedRectangle(cornerRadius: 8)
                                .fill(shapeColor)
                                .frame(width: shapeSize, height: shapeSize)
                        case .trail, .hike, .race:
                            Circle()
                                .fill(shapeColor)
                                .frame(width: shapeSize, height: shapeSize)
                        }
                    }

                    // Distance text
                    Text(distanceText)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
                }
                .overlay(alignment: .topTrailing) {
                    if isGym { GymBadge(done: true).offset(x: 3, y: -3) }
                }
                .transition(.scale.combined(with: .opacity))
            } else {
                // Past day with no distance: gray square, with a dumbbell for the gym
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(.systemGray4))
                    .frame(width: shapeSize, height: shapeSize)
                    .overlay {
                        if isGym {
                            Image(systemName: "dumbbell.fill").font(.system(size: 14))
                                .accessibilityLabel("Gym")
                        }
                    }
            }
        }
        .frame(height: 44)
        .contextMenu {
            if !isFuture {
                ForEach(availableTypes, id: \.self) { type in
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                            onSetDayType(type)
                        }
                    } label: {
                        Label(type.displayName, systemImage: symbolName(for: type))
                    }
                    .tint(colorForType(type))
                }
            }
        }
    }

    // MARK: Helpers

    private func symbolName(for type: DayType) -> String {
        switch type {
        case .normal:  return "square.fill"
        case .trail:   return "circle.fill"
        case .walk:    return "square.fill"
        case .hike:    return "circle.fill"
        case .workout: return "square.fill"
        case .race:    return "circle.fill"
        }
    }
}

