//
//  HealthKitManager.swift
//  kilog
//
//  Created by Willem van der Vorst on 08.04.26.
//

import Foundation
import HealthKit
import Combine

@MainActor
class HealthKitManager: ObservableObject {
    private let healthStore = HKHealthStore()
    @Published var weeklyMileage: [WeeklyMileage] = []
    @Published var dailyMileage: [DailyMileage] = []
    @Published var isAuthorized = false
    @Published var authorizationError: Error?
    var includeHiking: Bool = true
    
    // Request authorization to access HealthKit data
    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            return
        }
        
        let distanceType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)!
        let workoutType = HKObjectType.workoutType()
        
        do {
            try await healthStore.requestAuthorization(toShare: [], read: [distanceType, workoutType])
            isAuthorized = true
            await fetchWeeklyMileage()
            await fetchDailyMileage()
        } catch {
            authorizationError = error
        }
    }
    
    // Re-fetch all data (e.g. when hiking toggle changes)
    func refreshData() async {
        await fetchWeeklyMileage()
        await fetchDailyMileage()
    }
    
    // Fetch weekly running mileage for the past 16 weeks
    func fetchWeeklyMileage() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        
        var calendar = Calendar.current
        calendar.firstWeekday = 2 // Monday = 2
        
        let now = Date()
        var weeks: [WeeklyMileage] = []
        
        // Calculate 16 weeks of data
        for weekOffset in 0..<16 {
            // Calculate the start of the week (Monday)
            guard let weekStart = calendar.date(byAdding: .weekOfYear, value: -weekOffset, to: now),
                  let mondayOfWeek = calendar.dateInterval(of: .weekOfYear, for: weekStart)?.start,
                  let endOfSunday = calendar.date(byAdding: .day, value: 7, to: mondayOfWeek) else {
                continue
            }
            
            // Fetch distance for this week (Monday 00:00 to next Monday 00:00)
            let distance = await fetchRunningDistance(from: mondayOfWeek, to: endOfSunday)
            
            let weekData = WeeklyMileage(
                weekStartDate: mondayOfWeek,
                weekEndDate: endOfSunday,
                distanceInKm: distance
            )
            weeks.insert(weekData, at: 0) // Insert at beginning to maintain chronological order
        }
        
        weeklyMileage = weeks
    }
    
    // Fetch daily running mileage for the past 16 weeks
    func fetchDailyMileage() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        
        var calendar = Calendar.current
        calendar.firstWeekday = 2 // Monday = 2
        
        let now = Date()
        var days: [DailyMileage] = []
        
        // Get the start of the current week (Monday)
        guard let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start else {
            return
        }
        
        // Calculate 16 weeks = 112 days of data
        let numberOfWeeks = 16
        
        for weekOffset in 0..<numberOfWeeks {
            // Get the Monday of this week
            guard let weekStart = calendar.date(byAdding: .weekOfYear, value: -weekOffset, to: currentWeekStart) else {
                continue
            }
            
            // Iterate through each day of the week (0 = Monday, 6 = Sunday)
            for dayOfWeek in 0..<7 {
                guard let targetDate = calendar.date(byAdding: .day, value: dayOfWeek, to: weekStart),
                      let startOfDay = calendar.startOfDay(for: targetDate) as Date?,
                      let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
                    continue
                }
                
                // Fetch distance for this day
                let distance = await fetchRunningDistance(from: startOfDay, to: endOfDay)
                
                let dayData = DailyMileage(
                    date: startOfDay,
                    distanceInKm: distance,
                    weekOffset: weekOffset,
                    dayOfWeek: dayOfWeek
                )
                days.append(dayData)
            }
        }
        
        // Sort by date (oldest to newest)
        dailyMileage = days.sorted { $0.date < $1.date }
    }
    
    // Fetch running distance for a specific date range
    private func fetchRunningDistance(from startDate: Date, to endDate: Date) async -> Double {
        guard let distanceType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning) else {
            return 0.0
        }
        
        // Predicate for running workouts (includes outdoor, treadmill, and trail)
        let runningPredicate = HKQuery.predicateForWorkouts(with: .running)
        
        // Optionally include hiking workouts
        let workoutTypePredicate: NSPredicate
        if includeHiking {
            let hikingPredicate = HKQuery.predicateForWorkouts(with: .hiking)
            workoutTypePredicate = NSCompoundPredicate(orPredicateWithSubpredicates: [runningPredicate, hikingPredicate])
        } else {
            workoutTypePredicate = runningPredicate
        }
        
        // Predicate for date range - no options means workouts that overlap with the range
        let datePredicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])
        
        // Combine predicates with AND
        let compound = NSCompoundPredicate(andPredicateWithSubpredicates: [workoutTypePredicate, datePredicate])
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: compound,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                guard let workouts = samples as? [HKWorkout], error == nil else {
                    continuation.resume(returning: 0.0)
                    return
                }
                
                // Sum up the distances from all running workouts
                let totalMeters = workouts.reduce(0.0) { sum, workout in
                    let distance = workout.totalDistance?.doubleValue(for: .meter()) ?? 0.0
                    return sum + distance
                }
                
                // Convert meters to kilometers
                let kilometers = totalMeters / 1000.0
                continuation.resume(returning: kilometers)
            }
            
            self.healthStore.execute(query)
        }
    }
}

// Model for weekly mileage data
struct WeeklyMileage: Identifiable {
    let id = UUID()
    let weekStartDate: Date
    let weekEndDate: Date
    let distanceInKm: Double
    
    // Format for display (e.g., "Mar 15")
    var weekLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: weekStartDate)
    }
    
    // Week range format (e.g., "Week 15 Mar to 21 Mar")
    var weekRangeLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        
        let startStr = formatter.string(from: weekStartDate)
        
        // Calculate the actual end date (Sunday)
        guard let actualEndDate = Calendar.current.date(byAdding: .day, value: -1, to: weekEndDate) else {
            return "Week \(startStr) to \(formatter.string(from: weekEndDate))"
        }
        
        let endStr = formatter.string(from: actualEndDate)
        return "Week \(startStr) to \(endStr)"
    }
    
    // Week number for reference
    var weekNumber: Int {
        Calendar.current.component(.weekOfYear, from: weekStartDate)
    }
}

// Model for daily mileage data
struct DailyMileage: Identifiable {
    let id = UUID()
    let date: Date
    let distanceInKm: Double
    let weekOffset: Int // 0 = current week, 1 = last week, etc.
    let dayOfWeek: Int  // 0 = Monday, 6 = Sunday
    
    // Format for display (e.g., "Mon, Mar 15")
    var dateLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, MMM d"
        return formatter.string(from: date)
    }
}

