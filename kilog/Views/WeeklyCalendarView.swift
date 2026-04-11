//
//  WeeklyCalendarView.swift
//  kilog
//

import SwiftUI

// MARK: - Weekly Calendar View

struct WeeklyCalendarView: View {
    let dailyMileage: [DailyMileage]
    @ObservedObject var dayTypeManager: DayTypeManager
    @ObservedObject var settingsManager: SettingsManager

    private let daysOfWeek = ["M", "T", "W", "T", "F", "S", "S"]
    private let numberOfWeeks = 16

    private var distanceRange: (min: Double, max: Double) {
        let activeDays = dailyMileage.filter { $0.distanceInKm > 0 }
        guard let minDist = activeDays.map(\.distanceInKm).min(),
              let maxDist = activeDays.map(\.distanceInKm).max() else {
            return (0, 1)
        }
        return (minDist, max(maxDist, minDist + 0.1))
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
                Text("No running data available")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 40)
            } else {
                let range = distanceRange
                let grouped = mileageByWeek
                let useUniform = settingsManager.useUniformShapes
                let normalColor = settingsManager.normalRunColor
                let workoutCol = settingsManager.workoutColor
                let raceCol = settingsManager.raceColor
                let hikeCol = settingsManager.hikeColor

                VStack(spacing: 0) {
                    // Header row with day names
                    HStack(spacing: 4) {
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
                        WeekRow(
                            weekData: grouped[weekOffset] ?? [],
                            weekOffset: weekOffset,
                            dayTypeManager: dayTypeManager,
                            distanceRange: range,
                            useUniformShapes: useUniform,
                            normalRunColor: normalColor,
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
    @ObservedObject var dayTypeManager: DayTypeManager
    let distanceRange: (min: Double, max: Double)
    let useUniformShapes: Bool
    let normalRunColor: Color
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

    private func color(for dayType: DayType) -> Color {
        switch dayType {
        case .normal:  return normalRunColor
        case .workout: return workoutColor
        case .race:    return raceColor
        case .hike:    return hikeColor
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
                        DayCell(
                            distance: dayData.distanceInKm,
                            date: dayData.date,
                            dayType: dayTypeManager.getDayType(for: dayData.date),
                            distanceRange: distanceRange,
                            useUniformShapes: useUniformShapes,
                            dayColor: color(for: dayTypeManager.getDayType(for: dayData.date)),
                            onSetDayType: { type in
                                dayTypeManager.setDayType(for: dayData.date, type: type)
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
    let distanceRange: (min: Double, max: Double)
    let useUniformShapes: Bool
    let dayColor: Color
    let onSetDayType: (DayType) -> Void

    private let shapeSize: CGFloat = 40

    // MARK: Computed Properties

    private var isFuture: Bool {
        date > Date()
    }

    private var colorIntensity: Double {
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
                            case .normal:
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
                ForEach(DayType.allCases, id: \.self) { type in
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                            onSetDayType(type)
                        }
                    } label: {
                        Label(type.displayName, systemImage: symbolName(for: type))
                    }
                }
            }
        } preview: {
            EmptyView()
        }
    }

    // MARK: Helpers

    private func symbolName(for type: DayType) -> String {
        switch type {
        case .normal:  return "square.fill"
        case .workout: return "hexagon.fill"
        case .race:    return "hexagon.fill"
        case .hike:    return "circle.fill"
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

