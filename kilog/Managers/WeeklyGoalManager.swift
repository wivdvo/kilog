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
    // Explicit goals per week. A removed goal is kept as 0, so that iCloud sync
    // passes the removal on instead of restoring the goal from another device.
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
            guard !isLoading, defaultWeeklyGoal != oldValue else { return }
            recordDefaultGoalChange(from: oldValue)
            saveDefaultGoal()
        }
    }

    /// Default goals over time: each entry applies from its week until the next
    /// entry, and 0 means no default. Past weeks are judged by the default that
    /// applied then, so changing it never rewrites earlier results. Empty until
    /// the first change, when the default has applied to every week so far.
    private var defaultGoalHistory: [String: Double] = [:]
    // Sorts before every week key.
    private static let firstHistoryKey = "0000-00-00"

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
    private let defaultGoalHistoryKey: String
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
        defaultGoalHistoryKey = "defaultGoalHistory" + suffix
        streakModeKey = "streakUsesDefaultGoalOnly" + suffix
        loadFromUserDefaults()
    }
    
    // MARK: Public API
    
    func setGoal(for date: Date, goal: Double?) {
        setGoals([(date, goal)])
    }

    func removeGoals(for weeks: [Date]) {
        setGoals(weeks.map { ($0, nil) })
    }

    private func setGoals(_ goals: [(week: Date, goal: Double?)]) {
        var updated = weeklyGoals
        for (week, goal) in goals {
            let key = weekKey(for: week)
            if let goal, goal > 0 {
                updated[key] = goal
            } else if updated[key] != nil {
                updated[key] = 0
            }
        }
        guard updated != weeklyGoals else { return }
        weeklyGoals = updated
        saveToUserDefaults()
    }
    
    func getGoal(for date: Date) -> Double? {
        guard let goal = weeklyGoals[weekKey(for: date)], goal > 0 else { return nil }
        return goal
    }

    /// The default goal that applies to a week: the current default for this
    /// week and later ones, and for past weeks the one in force at the time.
    func defaultGoal(for date: Date) -> Double? {
        let key = weekKey(for: date)
        var goal = defaultWeeklyGoal
        if key < weekKey(for: Date()),
           let start = defaultGoalHistory.keys.filter({ $0 <= key }).max() {
            goal = defaultGoalHistory[start]
        }
        guard let goal, goal > 0 else { return nil }
        return goal
    }

    /// The goal that actually applies to a week: an explicit per-week goal if
    /// set, otherwise the default goal for that week. Used for chart markers, streaks
    /// and completion assessment. `getGoal(for:)` stays explicit-only so the
    /// "set a goal" banner keeps prompting even when only a default is set.
    func effectiveGoal(for date: Date) -> Double? {
        if let explicit = getGoal(for: date) {
            return explicit
        }
        return defaultGoal(for: date)
    }

    /// The goal used to assess streaks for a given week. Normally the effective
    /// goal, but when `streakUsesDefaultGoalOnly` is set, only the default goal
    /// counts — per-week explicit goals are ignored.
    func streakGoal(for date: Date) -> Double? {
        streakUsesDefaultGoalOnly ? defaultGoal(for: date) : effectiveGoal(for: date)
    }

    // MARK: Planning

    // This week included. The upper limit is this week and a year.
    private static let planLength = 12...53

    /// The weeks whose goals can be planned, starting with this week: up to the
    /// last race or the last goal already set, whichever is later. Goals belong to
    /// weeks and not to races, so they stay when a race moves or is deleted.
    func weeksToPlan(raceDates: [Date], now: Date = Date()) -> [Date] {
        let calendar = Self.mondayCalendar
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }

        let lastGoal = weeklyGoals.filter { $0.value > 0 }.keys.max().flatMap { Self.keyFormatter.date(from: $0) }
        var count = 0
        if let last = (raceDates + [lastGoal].compactMap { $0 }).max(),
           let lastWeek = calendar.dateInterval(of: .weekOfYear, for: last)?.start {
            count = (calendar.dateComponents([.weekOfYear], from: thisWeek, to: lastWeek).weekOfYear ?? 0) + 1
        }
        count = min(max(count, Self.planLength.lowerBound), Self.planLength.upperBound)
        return (0..<count).compactMap { calendar.date(byAdding: .weekOfYear, value: $0, to: thisWeek) }
    }

    /// The weeks after `week` that have a goal of their own.
    func plannedWeeks(after week: Date, in weeks: [Date]) -> [Date] {
        weeks.filter { $0 > week && getGoal(for: $0) != nil }
    }

    /// Where the weeks without a goal of their own are between `week` and the
    /// nearest planned week: the one before it or, when there is nothing to fill
    /// there, the one after it. Empty when `week` has no goal itself.
    func unplannedWeeks(nextTo week: Date, in weeks: [Date]) -> Range<Int> {
        guard let index = weeks.firstIndex(of: week), getGoal(for: week) != nil else { return 0..<0 }
        if let previous = weeks[..<index].lastIndex(where: { getGoal(for: $0) != nil }), index - previous > 1 {
            return previous + 1..<index
        }
        if let next = weeks[(index + 1)...].firstIndex(where: { getGoal(for: $0) != nil }), next - index > 1 {
            return index + 1..<next
        }
        return 0..<0
    }

    /// Plans the weeks in `gap` in even steps between the goals on either side.
    func fillGoals(_ gap: Range<Int>, in weeks: [Date]) {
        guard !gap.isEmpty, weeks.indices.contains(gap.lowerBound - 1), weeks.indices.contains(gap.upperBound),
              let start = getGoal(for: weeks[gap.lowerBound - 1]),
              let end = getGoal(for: weeks[gap.upperBound]) else { return }
        let step = (end - start) / Double(gap.count + 1)
        setGoals(gap.enumerated().map { offset, index in
            (weeks[index], (start + step * Double(offset + 1)).rounded())
        })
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

            // Default-goal rule: complete only if a default goal applied and was met.
            let defaultAchieved: Bool
            if let def = defaultGoal(for: week.weekStartDate) {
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
                // 16-week data window. The completion record (synced via iCloud) is the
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

    /// The streak once this week is over, if it ends with `distanceInKm`.
    func streakAfterThisWeek(distanceInKm: Double) -> Int {
        // Like in `currentStreak`, a week without a goal changes nothing.
        guard let goal = streakGoal(for: Date()) else { return currentStreak }
        return distanceInKm >= goal ? currentStreak + 1 : 0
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
        let goalKeys = Set(weeklyGoals.filter { $0.value > 0 }.keys).union(completedWeeks)
        let goalDates = goalKeys.compactMap { formatter.date(from: $0) }
        guard let earliest = goalDates.min(), let latest = goalDates.max() else { return 0 }

        var longest = 0
        var current = 0
        var checkDate = earliest

        while checkDate <= latest {
            let key = formatter.string(from: checkDate)
            if completedWeeks.contains(key) {
                // Completed weeks always count (see currentStreak).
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

    // An unset default is stored as 0 rather than removed, so that iCloud sync
    // passes it on instead of restoring the old goal from another device.
    private func saveDefaultGoal() {
        let goal = defaultWeeklyGoal ?? 0
        UserDefaults.standard.set(goal, forKey: defaultGoalKey)
        CloudSyncManager.store.set(goal, forKey: defaultGoalKey)
    }

    private func recordDefaultGoalChange(from oldValue: Double?) {
        if defaultGoalHistory.isEmpty {
            defaultGoalHistory[Self.firstHistoryKey] = oldValue ?? 0
        }
        defaultGoalHistory[weekKey(for: Date())] = defaultWeeklyGoal ?? 0
        UserDefaults.standard.set(defaultGoalHistory, forKey: defaultGoalHistoryKey)
        CloudSyncManager.store.set(defaultGoalHistory, forKey: defaultGoalHistoryKey)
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
            defaultWeeklyGoal = goal > 0 ? goal : nil
        }
        if let dict = UserDefaults.standard.dictionary(forKey: defaultGoalHistoryKey) as? [String: Double] {
            defaultGoalHistory = dict
        }
        if UserDefaults.standard.object(forKey: streakModeKey) != nil {
            streakUsesDefaultGoalOnly = UserDefaults.standard.bool(forKey: streakModeKey)
        }
    }
}
