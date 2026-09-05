//
//  WeeklyGoalManager.swift
//  kilog
//

import Foundation
import Observation

// MARK: - Weekly Goal Manager

@MainActor
@Observable
final class WeeklyGoalManager {
    private(set) var weeklyGoals: [String: Double] = [:]

    // Two independent completion records per week, one per streak rule, so the
    // streak can be computed under either rule without the (16-week) mileage
    // window — and toggling the streak mode never loses history. Both sync to
    // iCloud.
    private(set) var completedWeeksDefaultOnly: Set<String> = []  // met the default goal
    private(set) var completedWeeksEffective: Set<String> = []    // met the effective (per-week → default) goal

    /// The completion set that applies under the current streak mode. Used by
    /// the UI (week checkmarks) and the streak calculations.
    var completedWeeks: Set<String> {
        streakUsesDefaultGoalOnly ? completedWeeksDefaultOnly : completedWeeksEffective
    }

    /// Optional fallback goal applied to any week without an explicit goal.
    /// Persisted separately from per-week goals; `nil` means unset.
    var defaultWeeklyGoal: Double? {
        didSet {
            guard defaultWeeklyGoal != oldValue else { return }
            saveDefaultGoal()
        }
    }

    /// When true, streaks are assessed against the default weekly goal only,
    /// ignoring per-week explicit goals. When false (default), streaks use the
    /// effective goal (per-week goal, falling back to the default).
    var streakUsesDefaultGoalOnly: Bool = false {
        didSet {
            guard streakUsesDefaultGoalOnly != oldValue else { return }
            saveStreakMode()
        }
    }

    // Storage keys are namespaced per activity. Running uses the original,
    // unsuffixed keys for backward compatibility; cycling gets its own set so
    // the two activities keep entirely separate goals, streaks and defaults.
    private let userDefaultsKey: String
    private let completedWeeksDefaultOnlyKey: String
    private let completedWeeksEffectiveKey: String
    private let legacyCompletedWeeksKey: String  // old single set, for one-time migration
    private let defaultGoalKey: String
    private let streakModeKey: String
    @ObservationIgnored private var isLoading = false

    // Cached rather than re-allocated on every key computation — DateFormatter
    // creation is expensive and these run inside streak/render hot paths.
    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static var mondayCalendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        return cal
    }

    init(namespace: String = "") {
        let suffix = namespace.isEmpty ? "" : "_" + namespace
        userDefaultsKey = "weeklyGoals" + suffix
        completedWeeksDefaultOnlyKey = "completedWeeksDefaultOnly" + suffix
        completedWeeksEffectiveKey = "completedWeeksEffective" + suffix
        legacyCompletedWeeksKey = "completedWeeks" + suffix
        defaultGoalKey = "defaultWeeklyGoal" + suffix
        streakModeKey = "streakUsesDefaultGoalOnly" + suffix
        loadFromUserDefaults()
        cleanupOldGoals()
    }
    
    // MARK: Public API
    
    func setGoal(for date: Date, goal: Double?) {
        let key = weekKey(for: date)
        if let goal = goal, goal > 0 {
            guard weeklyGoals[key] != goal else { return }
            weeklyGoals[key] = goal
        } else {
            guard weeklyGoals[key] != nil else { return }
            weeklyGoals.removeValue(forKey: key)
        }
        saveToUserDefaults()
    }
    
    func getGoal(for date: Date) -> Double? {
        let key = weekKey(for: date)
        return weeklyGoals[key]
    }

    /// The goal that actually applies to a week: an explicit per-week goal if
    /// set, otherwise the default weekly goal. Used for chart markers, streaks
    /// and completion assessment. `getGoal(for:)` stays explicit-only so the
    /// "set a goal" banner keeps prompting even when only a default is set.
    func effectiveGoal(for date: Date) -> Double? {
        if let explicit = getGoal(for: date) {
            return explicit
        }
        if let def = defaultWeeklyGoal, def > 0 {
            return def
        }
        return nil
    }

    /// The goal used to assess streaks for a given week. Normally the effective
    /// goal, but when `streakUsesDefaultGoalOnly` is set, only the default goal
    /// counts — per-week explicit goals are ignored.
    private func streakGoal(for date: Date) -> Double? {
        if streakUsesDefaultGoalOnly {
            if let def = defaultWeeklyGoal, def > 0 {
                return def
            }
            return nil
        }
        return effectiveGoal(for: date)
    }

    // MARK: Streak
    
    /// Assess completed weeks based on actual mileage vs goals.
    /// Call this whenever weekly mileage data updates.
    func assessCompletedWeeks(weeklyMileage: [WeeklyMileage]) {
        // Only assess weeks that have ended (not the current week)
        let now = Date()
        var changed = false

        for week in weeklyMileage {
            guard week.weekEndDate <= now else { continue }
            let key = weekKey(for: week.weekStartDate)

            // Default-goal rule: complete only if a default goal exists and was met.
            let defaultAchieved: Bool
            if let def = defaultWeeklyGoal, def > 0 {
                defaultAchieved = week.distanceInKm >= def
            } else {
                defaultAchieved = false
            }
            changed = updateMembership(&completedWeeksDefaultOnly, key: key, achieved: defaultAchieved) || changed

            // Effective-goal rule: per-week explicit goal, falling back to default.
            let effectiveAchieved: Bool
            if let eff = effectiveGoal(for: week.weekStartDate) {
                effectiveAchieved = week.distanceInKm >= eff
            } else {
                effectiveAchieved = false
            }
            changed = updateMembership(&completedWeeksEffective, key: key, achieved: effectiveAchieved) || changed
        }

        if changed {
            saveCompletedWeeks()
        }
    }

    /// Insert or remove `key` in `set` to match `achieved`. Returns whether the
    /// set changed.
    private func updateMembership(_ set: inout Set<String>, key: String, achieved: Bool) -> Bool {
        if achieved && !set.contains(key) {
            set.insert(key)
            return true
        }
        if !achieved && set.contains(key) {
            set.remove(key)
            return true
        }
        return false
    }
    
    /// Current streak: number of consecutive completed weeks ending at the most recent past week.
    var currentStreak: Int {
        let calendar = Self.mondayCalendar
        let formatter = Self.keyFormatter

        guard let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else {
            return 0
        }

        var streak = 0
        // Start from the week before the current week and go backwards
        var checkDate = calendar.date(byAdding: .weekOfYear, value: -1, to: currentWeekStart)!

        while true {
            let key = formatter.string(from: checkDate)
            if completedWeeks.contains(key) {
                // A completed week always extends the streak — even beyond the
                // 16-week data window, where its per-week goal may have been
                // pruned. The completion record (synced via iCloud) is the
                // source of truth, so streaks aren't capped at 16 weeks.
                streak += 1
            } else if streakGoal(for: checkDate) != nil {
                // Had a goal but didn't meet it — streak ends.
                break
            } else {
                // No goal set for this week — skip it (don't break the streak).
                // But stop if we go back more than a year.
                if let oneYearAgo = calendar.date(byAdding: .year, value: -1, to: Date()),
                   checkDate < oneYearAgo {
                    break
                }
            }
            checkDate = calendar.date(byAdding: .weekOfYear, value: -1, to: checkDate)!
        }

        return streak
    }

    /// Longest streak ever achieved.
    ///
    /// Walks consecutive calendar weeks from the earliest goal week to the most
    /// recent one, using the same rules as `currentStreak`: a completed goal
    /// week extends the streak, a missed goal week resets it, and a week with no
    /// goal is skipped without breaking the streak. This keeps the two stats
    /// consistent (previously `longestStreak` treated non-adjacent goal weeks as
    /// consecutive, which could disagree with `currentStreak`).
    var longestStreak: Int {
        let calendar = Self.mondayCalendar
        let formatter = Self.keyFormatter

        // Earliest and latest weeks that ever had a goal, as week-start dates.
        // Include assessed (completed) weeks so a default-only goal — which has
        // no entry in `weeklyGoals` — still contributes to the range.
        let goalKeys = Set(weeklyGoals.keys).union(completedWeeks)
        let goalDates = goalKeys.compactMap { formatter.date(from: $0) }
        guard let earliest = goalDates.min(), let latest = goalDates.max() else { return 0 }

        var longest = 0
        var current = 0
        var checkDate = earliest

        while checkDate <= latest {
            let key = formatter.string(from: checkDate)
            if completedWeeks.contains(key) {
                // Completed weeks always count, even if their goal was later
                // pruned (see currentStreak).
                current += 1
                longest = max(longest, current)
            } else if streakGoal(for: checkDate) != nil {
                // Had a goal but missed it — reset.
                current = 0
            }
            // Weeks without a goal are skipped without breaking the streak.
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: checkDate) else { break }
            checkDate = next
        }

        return longest
    }
    
    /// Reload goals from local defaults (after an iCloud sync merge).
    func reload() {
        loadFromUserDefaults()
    }

    private func saveCompletedWeeks() {
        let defaultOnly = completedWeeksDefaultOnly.sorted()
        let effective = completedWeeksEffective.sorted()
        UserDefaults.standard.set(defaultOnly, forKey: completedWeeksDefaultOnlyKey)
        UserDefaults.standard.set(effective, forKey: completedWeeksEffectiveKey)
        CloudSyncManager.store.set(defaultOnly, forKey: completedWeeksDefaultOnlyKey)
        CloudSyncManager.store.set(effective, forKey: completedWeeksEffectiveKey)
    }
    
    // MARK: Cleanup

    private func cleanupOldGoals() {
        let formatter = Self.keyFormatter
        guard let cutoff = Calendar.current.date(byAdding: .weekOfYear, value: -16, to: Date()) else { return }
        let before = weeklyGoals.count
        weeklyGoals = weeklyGoals.filter { key, _ in
            guard let date = formatter.date(from: key) else { return false }
            return date >= cutoff
        }
        if weeklyGoals.count != before {
            saveToUserDefaults()
        }
    }

    // MARK: Persistence
    
    private func weekKey(for date: Date) -> String {
        guard let weekStart = Self.mondayCalendar.dateInterval(of: .weekOfYear, for: date)?.start else {
            return ""
        }
        return Self.keyFormatter.string(from: weekStart)
    }
    
    private func saveToUserDefaults() {
        UserDefaults.standard.set(weeklyGoals, forKey: userDefaultsKey)
        CloudSyncManager.store.set(weeklyGoals, forKey: userDefaultsKey)
    }

    private func saveDefaultGoal() {
        guard !isLoading else { return }
        if let goal = defaultWeeklyGoal, goal > 0 {
            UserDefaults.standard.set(goal, forKey: defaultGoalKey)
            CloudSyncManager.store.set(goal, forKey: defaultGoalKey)
        } else {
            UserDefaults.standard.removeObject(forKey: defaultGoalKey)
            CloudSyncManager.store.removeObject(forKey: defaultGoalKey)
        }
    }

    private func saveStreakMode() {
        guard !isLoading else { return }
        UserDefaults.standard.set(streakUsesDefaultGoalOnly, forKey: streakModeKey)
        CloudSyncManager.store.set(streakUsesDefaultGoalOnly, forKey: streakModeKey)
    }

    private func loadFromUserDefaults() {
        isLoading = true
        defer { isLoading = false }
        if let dict = UserDefaults.standard.dictionary(forKey: userDefaultsKey) as? [String: Double] {
            weeklyGoals = dict
        }
        let hasNewSets = UserDefaults.standard.object(forKey: completedWeeksDefaultOnlyKey) != nil
            || UserDefaults.standard.object(forKey: completedWeeksEffectiveKey) != nil
        if let arr = UserDefaults.standard.stringArray(forKey: completedWeeksDefaultOnlyKey) {
            completedWeeksDefaultOnly = Set(arr)
        }
        if let arr = UserDefaults.standard.stringArray(forKey: completedWeeksEffectiveKey) {
            completedWeeksEffective = Set(arr)
        }
        // One-time migration: seed both new sets from the old single set the
        // first time this version runs (best-effort — the old set was assessed
        // under whichever mode was active).
        if !hasNewSets, let legacy = UserDefaults.standard.stringArray(forKey: legacyCompletedWeeksKey) {
            let migrated = Set(legacy)
            completedWeeksDefaultOnly = migrated
            completedWeeksEffective = migrated
        }
        if UserDefaults.standard.object(forKey: defaultGoalKey) != nil {
            let goal = UserDefaults.standard.double(forKey: defaultGoalKey)
            if goal > 0 { defaultWeeklyGoal = goal }
        }
        if UserDefaults.standard.object(forKey: streakModeKey) != nil {
            streakUsesDefaultGoalOnly = UserDefaults.standard.bool(forKey: streakModeKey)
        }
    }
}
