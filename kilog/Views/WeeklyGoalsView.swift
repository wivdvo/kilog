//
//  WeeklyGoalsView.swift
//  kilog
//

import SwiftUI
import Observation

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
                goalManager: goalManager,
                activity: activity
            )
            // Re-mount when the activity changes so the list rebuilds its
            // editing state and week rows against the new activity's data.
            .id(activity)
        }
        .appBackground()
    }
}

// MARK: - Weekly Goals View

struct WeeklyGoalsView: View {
    let weeklyMileage: [WeeklyMileage]
    var goalManager: WeeklyGoalManager
    var activity: ActivityMode = .run
    var showDoneButton: Bool = false
    
    @State private var allWeeksForGoalSetting: [GoalWeek] = []
    @State private var streakRow = GlowingRow()
    @FocusState private var focusedField: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    
    private var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        return cal
    }
    
    // MARK: Helpers
    
    private func isWeekEditable(_ week: WeeklyMileage) -> Bool {
        guard let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else {
            return false
        }
        return week.weekStartDate >= currentWeekStart
    }

    private func saveAllPendingEdits() {
        for entry in allWeeksForGoalSetting {
            guard let text = entry.draft.text else { continue }
            if text.isEmpty {
                goalManager.setGoal(for: entry.week.weekStartDate, goal: nil)
            } else if let goalValue = Double(text), goalValue > 0 {
                goalManager.setGoal(for: entry.week.weekStartDate, goal: goalValue)
            }
            entry.draft.text = nil
        }
    }
    

    private func setupWeeks() {
        var weeks = weeklyMileage

        // Add the current week if the data doesn't reach it (not loaded yet, or
        // loaded last week), and the 2 weeks after it.
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday

        if let currentWeekStart = cal.dateInterval(of: .weekOfYear, for: Date())?.start {
            let lastExistingStart = weeklyMileage.last?.weekStartDate ?? .distantPast

            for i in 0...2 {
                guard let start = cal.date(byAdding: .weekOfYear, value: i, to: currentWeekStart),
                      let end = cal.date(byAdding: .day, value: 7, to: start),
                      start > lastExistingStart else { continue }

                weeks.append(WeeklyMileage(
                    weekStartDate: start,
                    weekEndDate: end,
                    distanceInKm: 0
                ))
            }
        }

        // Retain drafts outside the lazy list so scrolling doesn't discard edits.
        let drafts = Dictionary(allWeeksForGoalSetting.map { ($0.id, $0.draft) },
                                uniquingKeysWith: { first, _ in first })
        allWeeksForGoalSetting = weeks.map {
            GoalWeek(week: $0, draft: drafts[$0.id] ?? GoalDraft())
        }
    }
    
    // MARK: Body
    
    var body: some View {
        List {
            Section {
                GoalStreakSummary(weeklyMileage: weeklyMileage, goalManager: goalManager, activity: activity)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { streakRow.frame = $0 }
                    .onDisappear { streakRow.frame = nil }
                    // Has to come last: the modifiers above would hide it from the list.
                    .listRowInsets(EdgeInsets())
            } header: {
                Text("Goal Streak (weeks)")
            }
            
            Section {
                Text("Set weekly distance goals for each week. Goals will appear as diamonds on your mileage chart.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            
            Section {
                ForEach(allWeeksForGoalSetting.reversed()) { entry in
                    let week = entry.week
                    WeekGoalRow(
                        week: week,
                        goalManager: goalManager,
                        draft: entry.draft,
                        focusedField: $focusedField,
                        isFutureWeek: week.weekStartDate > Date(),
                        isEditable: isWeekEditable(week)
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
        .scrollDismissesKeyboard(.immediately)
        // Transparent, so GoalsView's background runs behind the picker and list.
        .scrollContentBackground(.hidden)
        .background {
            RowGlow(row: streakRow)
                // The list cuts its rows off below the picker, so fade the glow out there too.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: 40)
                        Color.black
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
        }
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
        // Follow new data and new weeks while the tab stays open.
        .onChange(of: weeklyMileage) { setupWeeks() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { setupWeeks() }
        }
        // Switching Run / Bike or tabs removes the rows before they see the
        // focus change, so save whatever is still being typed.
        .onDisappear { saveAllPendingEdits() }
    }
}

/// Where the streak's row is on screen. List rows can't hand anchors to the views
/// around the list, so the row reports its frame here. It is a class so that
/// scrolling redraws only the glow, not the list.
@MainActor
@Observable
private final class GlowingRow {
    var frame: CGRect?
}

/// The glow of the streak's row, behind the list.
private struct RowGlow: View {
    let row: GlowingRow

    var body: some View {
        GeometryReader { proxy in
            if let frame = row.frame {
                let origin = proxy.frame(in: .global).origin
                CardGlow(color: SettingsManager.defaultPrimaryColor)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX - origin.x, y: frame.midY - origin.y)
            }
        }
    }
}

// Streaks observe the goal model independently of the list's editing state.
private struct GoalStreakSummary: View {
    let weeklyMileage: [WeeklyMileage]
    var goalManager: WeeklyGoalManager
    let activity: ActivityMode

    private var currentWeek: WeeklyMileage? {
        let now = Date()
        return weeklyMileage.last { $0.weekStartDate <= now && now < $0.weekEndDate }
    }

    private var weekProgress: Double {
        guard let currentWeek, let goal = goalManager.streakGoal(for: currentWeek.weekStartDate) else { return 0 }
        return currentWeek.distanceInKm / goal
    }

    var body: some View {
        streakView
    }

    private var streakView: GoalStreakView {
        #if DEBUG
        // `-demoStreak 30 -demoLongest 40` shows any streak; add `-shownStreak 29`
        // to choose where the animation starts.
        let demo = UserDefaults.standard
        if demo.object(forKey: "demoStreak") != nil {
            return GoalStreakView(currentStreak: demo.integer(forKey: "demoStreak"),
                                  longestStreak: max(demo.integer(forKey: "demoStreak"), demo.integer(forKey: "demoLongest")),
                                  weekProgress: 0.6, isUpToDate: true, activity: activity)
        }
        #endif
        return GoalStreakView(currentStreak: goalManager.currentStreak, longestStreak: goalManager.longestStreak,
                              weekProgress: weekProgress, isUpToDate: currentWeek != nil, activity: activity)
    }
}

private struct GoalWeek: Identifiable {
    var id: Date { week.id }
    let week: WeeklyMileage
    let draft: GoalDraft
}

@MainActor
@Observable
final class GoalDraft {
    var text: String?
}

// MARK: - Week Goal Row

struct WeekGoalRow: View {
    let week: WeeklyMileage
    var goalManager: WeeklyGoalManager
    var draft: GoalDraft
    var focusedField: FocusState<String?>.Binding
    var isFutureWeek: Bool = false
    var isEditable: Bool = true
    
    // MARK: Computed Properties
    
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
                if let editing = draft.text {
                    return editing
                }
                if let goal = currentGoal {
                    return String(format: "%.0f", goal)
                }
                return ""
            },
            set: { newValue in
                draft.text = newValue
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
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .insetPanel()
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
        guard let text = draft.text else { return }
        
        if text.isEmpty {
            goalManager.setGoal(for: week.weekStartDate, goal: nil)
        } else if let goalValue = Double(text), goalValue > 0 {
            goalManager.setGoal(for: week.weekStartDate, goal: goalValue)
        }
        
        draft.text = nil
    }
}
