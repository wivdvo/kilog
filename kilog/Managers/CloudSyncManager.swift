//
//  CloudSyncManager.swift
//  kilog
//

import Foundation
import Observation

// MARK: - Cloud Sync Manager

/// Syncs the app's data across a user's devices via iCloud's key-value store
/// (`NSUbiquitousKeyValueStore`). All data already lives in `UserDefaults`, so
/// this manager mirrors a fixed set of keys between the local defaults and the
/// cloud store: it reconciles on launch, pushes local writes (the individual
/// managers write to the cloud store as they save), and pulls remote changes
/// when they arrive, reloading the affected managers.
///
/// Merges favour keeping data over losing it: dictionaries and collections are
/// unioned (cloud wins on a per-entry conflict), scalars take the cloud value
/// when present. This means a deletion on one device may be resurrected by
/// another, which is an acceptable trade-off for a personal running log.
@MainActor
@Observable
final class CloudSyncManager {
    static let store = NSUbiquitousKeyValueStore.default

    // Keys mirrored between UserDefaults and the cloud store. Must match the
    // keys used by the individual managers.
    private let dayTypesKey = "dayTypes"
    private let weeklyGoalsKey = "weeklyGoals"
    private let completedWeeksKey = "completedWeeks"  // legacy single set, still merged for migration
    private let completedWeeksDefaultOnlyKey = "completedWeeksDefaultOnly"
    private let completedWeeksEffectiveKey = "completedWeeksEffective"
    private let defaultGoalKey = "defaultWeeklyGoal"
    private let streakModeKey = "streakUsesDefaultGoalOnly"
    // Cycling goals live under their own namespaced keys.
    private let cyclingWeeklyGoalsKey = "weeklyGoals_bike"
    private let cyclingCompletedWeeksKey = "completedWeeks_bike"  // legacy
    private let cyclingCompletedWeeksDefaultOnlyKey = "completedWeeksDefaultOnly_bike"
    private let cyclingCompletedWeeksEffectiveKey = "completedWeeksEffective_bike"
    private let cyclingDefaultGoalKey = "defaultWeeklyGoal_bike"
    private let cyclingStreakModeKey = "streakUsesDefaultGoalOnly_bike"
    private let racesKey = "races_v1"
    private let settingKeys = [
        "settings_includeRunning",
        "settings_includeCycling",
        "settings_includeHiking",
        "settings_includeWalking",
        "settings_hideGoalMarkersWhenMet"
    ]

    private weak var dayTypeManager: DayTypeManager?
    private weak var weeklyGoalManager: WeeklyGoalManager?
    private weak var cyclingWeeklyGoalManager: WeeklyGoalManager?
    private weak var raceManager: RaceManager?
    private weak var settingsManager: SettingsManager?

    private var observer: NSObjectProtocol?

    /// Wire up the managers, begin observing remote changes, and perform an
    /// initial reconcile so both stores agree before the UI settles.
    func start(
        dayTypeManager: DayTypeManager,
        weeklyGoalManager: WeeklyGoalManager,
        cyclingWeeklyGoalManager: WeeklyGoalManager,
        raceManager: RaceManager,
        settingsManager: SettingsManager
    ) {
        self.dayTypeManager = dayTypeManager
        self.weeklyGoalManager = weeklyGoalManager
        self.cyclingWeeklyGoalManager = cyclingWeeklyGoalManager
        self.raceManager = raceManager
        self.settingsManager = settingsManager

        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: Self.store,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.reconcileAndReload()
            }
        }

        Self.store.synchronize()
        reconcileAndReload()
    }

    /// Nudge the cloud store to exchange changes. Called when the scene becomes
    /// active or moves to the background.
    func synchronize() {
        Self.store.synchronize()
    }

    // MARK: - Reconcile

    private func reconcileAndReload() {
        mergeDictionary(key: dayTypesKey)
        mergeDictionary(key: weeklyGoalsKey)
        mergeStringSet(key: completedWeeksKey)
        mergeStringSet(key: completedWeeksDefaultOnlyKey)
        mergeStringSet(key: completedWeeksEffectiveKey)
        mergeScalar(key: defaultGoalKey)
        mergeScalar(key: streakModeKey)
        mergeDictionary(key: cyclingWeeklyGoalsKey)
        mergeStringSet(key: cyclingCompletedWeeksKey)
        mergeStringSet(key: cyclingCompletedWeeksDefaultOnlyKey)
        mergeStringSet(key: cyclingCompletedWeeksEffectiveKey)
        mergeScalar(key: cyclingDefaultGoalKey)
        mergeScalar(key: cyclingStreakModeKey)
        mergeRaces(key: racesKey)
        for key in settingKeys { mergeScalar(key: key) }
        Self.store.synchronize()

        dayTypeManager?.reload()
        weeklyGoalManager?.reload()
        cyclingWeeklyGoalManager?.reload()
        raceManager?.reload()
        settingsManager?.reload()
    }

    // MARK: - Merge Helpers

    /// Union two `[String: Any]` dictionaries, cloud values winning on conflict,
    /// and write the result back to both stores.
    private func mergeDictionary(key: String) {
        let local = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        let cloud = Self.store.dictionary(forKey: key) ?? [:]
        guard !local.isEmpty || !cloud.isEmpty else { return }

        var merged = local
        for (k, v) in cloud { merged[k] = v }

        UserDefaults.standard.set(merged, forKey: key)
        Self.store.set(merged, forKey: key)
    }

    /// Union two string arrays (treated as sets) and write the result to both.
    private func mergeStringSet(key: String) {
        let local = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let cloud = Set((Self.store.array(forKey: key) as? [String]) ?? [])
        guard !local.isEmpty || !cloud.isEmpty else { return }

        let merged = Array(local.union(cloud))
        UserDefaults.standard.set(merged, forKey: key)
        Self.store.set(merged, forKey: key)
    }

    /// Merge encoded races by `id`, cloud entries winning on conflict.
    private func mergeRaces(key: String) {
        let decoder = JSONDecoder()
        let local = UserDefaults.standard.data(forKey: key)
            .flatMap { try? decoder.decode([Race].self, from: $0) } ?? []
        let cloud = Self.store.data(forKey: key)
            .flatMap { try? decoder.decode([Race].self, from: $0) } ?? []
        guard !local.isEmpty || !cloud.isEmpty else { return }

        var byId: [UUID: Race] = [:]
        for race in local { byId[race.id] = race }
        for race in cloud { byId[race.id] = race }
        let merged = Array(byId.values).sorted { $0.date < $1.date }

        if let data = try? JSONEncoder().encode(merged) {
            UserDefaults.standard.set(data, forKey: key)
            Self.store.set(data, forKey: key)
        }
    }

    /// For a scalar value, take the cloud value if present, otherwise push the
    /// local value up so a first-time device seeds the cloud.
    private func mergeScalar(key: String) {
        if let cloudValue = Self.store.object(forKey: key) {
            UserDefaults.standard.set(cloudValue, forKey: key)
        } else if let localValue = UserDefaults.standard.object(forKey: key) {
            Self.store.set(localValue, forKey: key)
        }
    }
}
