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
                let useUniform = settingsManager.useUniformShapes
                let normalColor = settingsManager.primaryColor
                let workoutCol = settingsManager.workoutColor
                let raceCol = settingsManager.raceColor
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
                            distanceScaling: scaling,
                            useUniformShapes: useUniform,
                            primaryColor: normalColor,
                            workoutColor: workoutCol,
                            raceColor: raceCol,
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
    let distanceScaling: (globalMin: Double, maxByType: [DayType: Double])
    let useUniformShapes: Bool
    let primaryColor: Color
    let workoutColor: Color
    let raceColor: Color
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
        case .normal:  return primaryColor
        case .workout: return workoutColor
        case .race:    return raceColor
        case .hike:    return hikeColor
        case .trail:   return hikeColor
        case .walk:    return workoutColor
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
                            distanceRange: type == .race ? nil : distanceScaling.maxByType[type].map { (min: distanceScaling.globalMin, max: $0) },
                            useUniformShapes: useUniformShapes,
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

// MARK: - Day Cell

struct DayCell: View {
    let distance: Double
    let date: Date
    let dayType: DayType
    let distanceRange: (min: Double, max: Double)?
    let useUniformShapes: Bool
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
                        if useUniformShapes {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(shapeColor)
                                .frame(width: shapeSize, height: shapeSize)
                        } else {
                            switch dayType {
                            case .normal, .trail, .walk:
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(shapeColor)
                                    .frame(width: shapeSize, height: shapeSize)
                            case .workout, .race:
                                Hexagon()
                                    .fill(shapeColor)
                                    .frame(width: shapeSize, height: shapeSize)
                            case .hike:
                                Circle()
                                    .fill(shapeColor)
                                    .frame(width: shapeSize, height: shapeSize)
                            }
                        }
                    }

                    // Distance text
                    Text(distanceText)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
                }
                .transition(.scale.combined(with: .opacity))
            } else {
                // Past day with no activity: gray square
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(.systemGray4))
                    .frame(width: shapeSize, height: shapeSize)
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
        case .workout: return "hexagon.fill"
        case .race:    return "hexagon.fill"
        case .hike:    return "circle.fill"
        case .trail:   return "square.fill"
        case .walk:    return "square.fill"
        }
    }
}

// MARK: - Custom Shapes

struct Hexagon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        
        let centerX = rect.midX
        let centerY = rect.midY
        let radius = min(rect.width, rect.height) / 2
        
        for i in 0..<6 {
            let angle = CGFloat(i) * .pi / 3 - .pi / 2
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

