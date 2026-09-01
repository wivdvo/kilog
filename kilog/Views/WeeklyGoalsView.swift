//
//  WeeklyGoalsView.swift
//  kilog
//

import SwiftUI

// Cached formatter shared by the goal views — avoids allocating a new
// DateFormatter for every row on every render.
private let weekKeyFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    return f
}()

// MARK: - Goals View (activity container)

/// Wraps the weekly-goals list with the Run / Bike pill switcher, mirroring the
/// Overview. The pill shares its state with the Overview via the same
/// `selectedActivity` app-storage key, and selects which activity's goals and
/// mileage the list works with.
struct GoalsView: View {
    var healthKitManager: HealthKitManager
    var runGoalManager: WeeklyGoalManager
    var cyclingGoalManager: WeeklyGoalManager
    var settingsManager: SettingsManager
    @AppStorage("selectedActivity") private var selectedActivity: ActivityMode = .run

    private var showActivityPicker: Bool {
        settingsManager.includeRunning && settingsManager.includeCycling
    }

    private var activity: ActivityMode {
        if settingsManager.includeRunning && settingsManager.includeCycling {
            return selectedActivity
        }
        return settingsManager.includeCycling && !settingsManager.includeRunning ? .bike : .run
    }

    private var goalManager: WeeklyGoalManager {
        activity == .bike ? cyclingGoalManager : runGoalManager
    }

    var body: some View {
        VStack(spacing: 0) {
            if showActivityPicker {
                Picker("Activity", selection: $selectedActivity) {
                    ForEach(ActivityMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
            }

            WeeklyGoalsView(
                weeklyMileage: healthKitManager.weeklyMileage(for: activity),
                goalManager: goalManager
            )
            // Re-mount when the activity changes so the list rebuilds its
            // editing state and week rows against the new activity's data.
            .id(activity)
        }
        .background(Color(white: 0.12))
    }
}

// MARK: - Weekly Goals View

struct WeeklyGoalsView: View {
    let weeklyMileage: [WeeklyMileage]
    var goalManager: WeeklyGoalManager
    var showDoneButton: Bool = false
    
    @State private var editingGoals: [String: String] = [:]
    @State private var allWeeksForGoalSetting: [WeeklyMileage] = []
    @FocusState private var focusedField: String?
    @Environment(\.dismiss) private var dismiss
    
    private var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        return cal
    }
    
    // MARK: Helpers
    
    private func weekKey(for date: Date) -> String {
        weekKeyFormatter.string(from: date)
    }
    
    private func isWeekEditable(_ week: WeeklyMileage) -> Bool {
        guard let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else {
            return false
        }
        return week.weekStartDate >= currentWeekStart
    }

    private func saveAllPendingEdits() {
        // Index weeks by key once rather than re-scanning (and re-allocating a
        // formatter) for every pending edit.
        let weeksByKey = Dictionary(
            allWeeksForGoalSetting.map { (weekKeyFormatter.string(from: $0.weekStartDate), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for (weekKey, text) in editingGoals {
            guard let week = weeksByKey[weekKey] else { continue }
            if text.isEmpty {
                goalManager.setGoal(for: week.weekStartDate, goal: nil)
            } else if let goalValue = Double(text), goalValue > 0 {
                goalManager.setGoal(for: week.weekStartDate, goal: goalValue)
            }
        }
        editingGoals.removeAll()
    }
    
    private func setupWeeks() {
        var weeks = weeklyMileage

        // Add future weeks (up to 2 weeks ahead from current week)
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday

        if let currentWeekStart = cal.dateInterval(of: .weekOfYear, for: Date())?.start {
            let lastExistingStart = weeklyMileage.last?.weekStartDate ?? currentWeekStart

            for i in 1...2 {
                guard let futureStart = cal.date(byAdding: .weekOfYear, value: i, to: currentWeekStart),
                      let futureEnd = cal.date(byAdding: .day, value: 7, to: futureStart),
                      futureStart > lastExistingStart else { continue }

                weeks.append(WeeklyMileage(
                    weekStartDate: futureStart,
                    weekEndDate: futureEnd,
                    distanceInKm: 0
                ))
            }
        }

        allWeeksForGoalSetting = weeks
    }
    
    // MARK: Body
    
    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    VStack(spacing: 4) {
                        Text("\(goalManager.currentStreak)")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(.orange)
                        Text("Current")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    
                    VStack(spacing: 4) {
                        Text("\(goalManager.longestStreak)")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(.orange.opacity(0.7))
                        Text("Longest")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 8)
                .listRowBackground(Color(white: 0.18))
            } header: {
                Text("Goal Streak (weeks)")
            }
            
            Section {
                Text("Set weekly distance goals for each week. Goals will appear as diamonds on your mileage chart.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color(white: 0.18))
            }
            
            Section {
                ForEach(allWeeksForGoalSetting.reversed()) { week in
                    WeekGoalRow(
                        week: week,
                        goalManager: goalManager,
                        editingGoals: $editingGoals,
                        focusedField: $focusedField,
                        isFutureWeek: week.weekStartDate > Date(),
                        isEditable: isWeekEditable(week)
                    )
                    .listRowBackground(Color(white: 0.18))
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
        .scrollDismissesKeyboard(.immediately)
        .scrollContentBackground(.hidden)
        .background(Color(white: 0.12))
        .onTapGesture {
            focusedField = nil
        }
        .toolbar {
            if showDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        focusedField = nil
                        saveAllPendingEdits()
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            setupWeeks()
            goalManager.assessCompletedWeeks(weeklyMileage: weeklyMileage)
        }
    }
}

// MARK: - Week Goal Row

struct WeekGoalRow: View {
    let week: WeeklyMileage
    var goalManager: WeeklyGoalManager
    @Binding var editingGoals: [String: String]
    var focusedField: FocusState<String?>.Binding
    var isFutureWeek: Bool = false
    var isEditable: Bool = true
    
    // MARK: Computed Properties
    
    private var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        return cal
    }
    
    private var weekKey: String {
        weekKeyFormatter.string(from: week.weekStartDate)
    }
    
    private var currentGoal: Double? {
        goalManager.getGoal(for: week.weekStartDate)
    }

    // Explicit goal falling back to the default — used for display and
    // achievement icons on non-editable weeks. The editable text field keeps
    // using `currentGoal` so the default never masquerades as an explicit goal.
    private var effectiveGoal: Double? {
        goalManager.effectiveGoal(for: week.weekStartDate)
    }
    
    private var goalText: Binding<String> {
        Binding(
            get: {
                if let editing = editingGoals[weekKey] {
                    return editing
                }
                if let goal = currentGoal {
                    return String(format: "%.0f", goal)
                }
                return ""
            },
            set: { newValue in
                editingGoals[weekKey] = newValue
            }
        )
    }
    
    // MARK: Body
    
    private var isGoalAchieved: Bool {
        !isEditable && effectiveGoal != nil && goalManager.completedWeeks.contains(weekKey)
    }

    private var isGoalFailed: Bool {
        !isEditable && effectiveGoal != nil && !goalManager.completedWeeks.contains(weekKey)
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(week.weekRangeLabel)
                        .font(.body)
                    if isGoalAchieved {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(.tint)
                    } else if isGoalFailed {
                        Image(systemName: "xmark.circle")
                            .foregroundStyle(.white)
                    }
                }

                if !isFutureWeek {
                    Text(String(format: "Actual: %.1f km", week.distanceInKm))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Upcoming")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            if isEditable {
                TextField("Goal", text: goalText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                    .focused(focusedField, equals: weekKey)
                    .onChange(of: focusedField.wrappedValue) { oldValue, newValue in
                        if oldValue == weekKey && newValue != weekKey {
                            saveGoal()
                        }
                    }
                    .onSubmit {
                        saveGoal()
                    }
            } else if let goal = effectiveGoal {
                Text(String(format: "%.0f", goal))
                    .foregroundStyle(.secondary)
                    .frame(width: 100, alignment: .trailing)
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
                    .frame(width: 100, alignment: .trailing)
            }
        }
    }
    
    // MARK: Persistence
    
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
