//
//  WeeklyGoalsView.swift
//  kilog
//

import SwiftUI
import Observation

// Cached, so that the rows don't allocate a new DateFormatter on every render.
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
    var raceManager: RaceManager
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
                races: raceManager.upcomingRaces,
                activity: activity
            )
            // Re-mount when the activity changes, so that the selected week and
            // whatever is being typed never carry over to the other activity.
            .id(activity)
        }
        .appBackground()
    }
}

// MARK: - Weekly Goals View

struct WeeklyGoalsView: View {
    let weeklyMileage: [WeeklyMileage]
    var goalManager: WeeklyGoalManager
    let races: [Race]
    var activity: ActivityMode = .run
    
    // Updated when the app returns, so that the weeks move on with the date.
    @State private var now = Date()
    @State private var selectedWeek: Date?
    @State private var streakRow = GlowingRow()
    @State private var isConfirmingClear = false
    @FocusState private var isEditingGoal: Bool
    @Environment(\.scenePhase) private var scenePhase

    private var weeks: [Date] {
        goalManager.weeksToPlan(raceDates: races.map(\.date), now: now)
    }
    
    // MARK: Body
    
    var body: some View {
        let weeks = weeks
        let thisWeek = weeks.first ?? now
        let laterGoals = goalManager.plannedWeeks(after: thisWeek, in: weeks)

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
                GoalPlanView(
                    goalManager: goalManager,
                    races: races,
                    weeks: weeks,
                    currentDistance: weeklyMileage.last { $0.weekStartDate <= now && now < $0.weekEndDate }?.distanceInKm ?? 0,
                    selection: $selectedWeek,
                    isEditing: $isEditingGoal
                )
                .listRowInsets(EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
            } header: {
                HStack {
                    Text("Upcoming Goals (km)")
                    Spacer()
                    if !laterGoals.isEmpty {
                        Button("Clear") {
                            isEditingGoal = false
                            isConfirmingClear = true
                        }
                        .confirmationDialog(
                            laterGoals.count == 1 ? "This removes the goal after this week."
                                : "This removes the \(laterGoals.count) goals after this week.",
                            isPresented: $isConfirmingClear, titleVisibility: .visible
                        ) {
                            Button("Clear Goals", role: .destructive) { goalManager.removeGoals(for: laterGoals) }
                        }
                    }
                }
            }
            
            Section {
                ForEach(weeklyMileage.filter { $0.weekStartDate < thisWeek }.reversed()) { week in
                    PastWeekRow(week: week, goalManager: goalManager)
                }
            } header: {
                HStack {
                    Text("Past Weeks")
                    Spacer()
                    Text("Goal (km)")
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
            isEditingGoal = false
        }
        .toolbar {
            if isEditingGoal {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isEditingGoal = false }
                }
            }
        }
        .onAppear {
            now = Date()
            // Start from this week each time: the reminder on the Overview leads here.
            selectedWeek = nil
            goalManager.assessCompletedWeeks(weeklyMileage: weeklyMileage)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { now = Date() }
        }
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
                CardGlow()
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

// MARK: - Past Week Row

private struct PastWeekRow: View {
    let week: WeeklyMileage
    var goalManager: WeeklyGoalManager

    private var goal: Double? { goalManager.effectiveGoal(for: week.weekStartDate) }

    private var isGoalAchieved: Bool {
        goalManager.completedWeeks.contains(weekKeyFormatter.string(from: week.weekStartDate))
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(week.weekRangeLabel)
                        .font(.body)
                    if goal != nil {
                        if isGoalAchieved {
                            Image(systemName: "checkmark.circle")
                                .foregroundStyle(.tint)
                        } else {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(.white)
                        }
                    }
                }
                Text(String(format: "Actual: %.1f km", week.distanceInKm))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(goal.map { String(format: "%.0f", $0) } ?? "—")
                .foregroundStyle(.secondary)
        }
    }
}
