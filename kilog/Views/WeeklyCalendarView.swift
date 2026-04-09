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
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily Log")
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
                            dailyMileage: dailyMileage,
                            weekOffset: weekOffset,
                            dayTypeManager: dayTypeManager,
                            settingsManager: settingsManager
                        )
                    }
                }
            }
        }
    }
}

// MARK: - Week Row

struct WeekRow: View {
    let dailyMileage: [DailyMileage]
    let weekOffset: Int
    @ObservedObject var dayTypeManager: DayTypeManager
    @ObservedObject var settingsManager: SettingsManager
    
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
                            dayTypeManager: dayTypeManager,
                            settingsManager: settingsManager
                        )
                        .frame(maxWidth: .infinity)
                    } else {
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

// MARK: - Day Cell

struct DayCell: View {
    let distance: Double
    let date: Date
    @ObservedObject var dayTypeManager: DayTypeManager
    @ObservedObject var settingsManager: SettingsManager
    
    // MARK: Computed Properties
    
    private var isToday: Bool {
        Calendar.current.isDateInToday(date)
    }
    
    private var isFuture: Bool {
        date > Date()
    }
    
    private var dayType: DayType {
        dayTypeManager.getDayType(for: date)
    }
    
    private var shapeSize: CGFloat {
        if distance == 0 || isFuture {
            return 0
        }
        let minSize: CGFloat = 26
        let maxSize: CGFloat = 46
        let normalizedDistance = min(distance / 20.0, 1.0)
        return minSize + (maxSize - minSize) * normalizedDistance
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
            if distance > 0 && !isFuture {
                ZStack {
                    // Background shape
                    Group {
                        if settingsManager.useUniformShapes {
                            Circle()
                                .fill(settingsManager.color(for: dayType))
                                .frame(width: shapeSize, height: shapeSize)
                        } else {
                            switch dayType {
                            case .normal:
                                Circle()
                                    .fill(settingsManager.color(for: dayType))
                                    .frame(width: shapeSize, height: shapeSize)
                            case .workout:
                                Hexagon()
                                    .fill(settingsManager.color(for: dayType))
                                    .frame(width: shapeSize, height: shapeSize)
                            case .long:
                                Circle()
                                    .fill(settingsManager.color(for: dayType))
                                    .frame(width: shapeSize, height: shapeSize)
                            case .hike:
                                let hikeSize = shapeSize * 1
                                Triangle()
                                    .fill(settingsManager.color(for: dayType))
                                    .frame(width: hikeSize, height: hikeSize)
                                    .offset(y: -hikeSize * 0.06)
                            }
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
                // Rest day dot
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
            EmptyView()
        }
    }
    
    // MARK: Helpers
    
    private func symbolName(for type: DayType) -> String {
        switch type {
        case .normal:  return "circle.fill"
        case .workout: return "hexagon.fill"
        case .long:    return "circle.fill"
        case .hike:    return "triangle.fill"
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

struct Triangle: Shape {
    var cornerRadius: CGFloat = 3

    func path(in rect: CGRect) -> Path {
        let points = [
            CGPoint(x: rect.midX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
        var path = Path()
        for i in 0..<3 {
            let prev = points[(i + 2) % 3]
            let curr = points[i]
            let next = points[(i + 1) % 3]

            let v1 = CGPoint(x: prev.x - curr.x, y: prev.y - curr.y)
            let v2 = CGPoint(x: next.x - curr.x, y: next.y - curr.y)
            let len1 = hypot(v1.x, v1.y)
            let len2 = hypot(v2.x, v2.y)
            let n1 = CGPoint(x: v1.x / len1, y: v1.y / len1)
            let n2 = CGPoint(x: v2.x / len2, y: v2.y / len2)

            let p1 = CGPoint(x: curr.x + n1.x * cornerRadius, y: curr.y + n1.y * cornerRadius)
            let p2 = CGPoint(x: curr.x + n2.x * cornerRadius, y: curr.y + n2.y * cornerRadius)

            if i == 0 {
                path.move(to: p1)
            } else {
                path.addLine(to: p1)
            }
            path.addQuadCurve(to: p2, control: curr)
        }
        path.closeSubpath()
        return path
    }
}
