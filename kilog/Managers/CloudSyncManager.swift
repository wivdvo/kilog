//
//  CloudSyncManager.swift
//  kilog
//

import Foundation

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
/// when present. A union would undo deletions, so those are synced as data:
/// removed goals are stored as 0, removed training sessions as an empty
/// dictionary, and deleted races are listed by id.
@MainActor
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
    private let defaultGoalHistoryKey = "defaultGoalHistory"
    private let streakModeKey = "streakUsesDefaultGoalOnly"
    // Cycling goals live under their own namespaced keys.
    private let cyclingWeeklyGoalsKey = "weeklyGoals_bike"
    private let cyclingCompletedWeeksKey = "completedWeeks_bike"  // legacy
    private let cyclingCompletedWeeksDefaultOnlyKey = "completedWeeksDefaultOnly_bike"
    private let cyclingCompletedWeeksEffectiveKey = "completedWeeksEffective_bike"
    private let cyclingDefaultGoalKey = "defaultWeeklyGoal_bike"
    private let cyclingDefaultGoalHistoryKey = "defaultGoalHistory_bike"
    private let cyclingStreakModeKey = "streakUsesDefaultGoalOnly_bike"
    private let racesKey = "races_v1"
    private let deletedRacesKey = "deletedRaces_v1"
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
    private weak var trainingPlanManager: TrainingPlanManager?

    private var observer: NSObjectProtocol?
    private var cloudNeedsSynchronization = false

    /// Wire up the managers, begin observing remote changes, and perform an
    /// initial reconcile so both stores agree before the UI settles.
    func start(
        dayTypeManager: DayTypeManager,
        weeklyGoalManager: WeeklyGoalManager,
        cyclingWeeklyGoalManager: WeeklyGoalManager,
        raceManager: RaceManager,
        settingsManager: SettingsManager,
        trainingPlanManager: TrainingPlanManager
    ) {
        self.dayTypeManager = dayTypeManager
        self.weeklyGoalManager = weeklyGoalManager
        self.cyclingWeeklyGoalManager = cyclingWeeklyGoalManager
        self.raceManager = raceManager
        self.settingsManager = settingsManager
        self.trainingPlanManager = trainingPlanManager

        if observer == nil {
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
        cloudNeedsSynchronization = false

        let dayTypesChanged = mergeDictionary(key: dayTypesKey)
        let runningGoalsChanged = [
            mergeDictionary(key: weeklyGoalsKey),
            mergeStringSet(key: completedWeeksKey),
            mergeStringSet(key: completedWeeksDefaultOnlyKey),
            mergeStringSet(key: completedWeeksEffectiveKey),
            mergeScalar(key: defaultGoalKey),
            mergeDictionary(key: defaultGoalHistoryKey),
            mergeScalar(key: streakModeKey)
        ].contains(true)
        let cyclingGoalsChanged = [
            mergeDictionary(key: cyclingWeeklyGoalsKey),
            mergeStringSet(key: cyclingCompletedWeeksKey),
            mergeStringSet(key: cyclingCompletedWeeksDefaultOnlyKey),
            mergeStringSet(key: cyclingCompletedWeeksEffectiveKey),
            mergeScalar(key: cyclingDefaultGoalKey),
            mergeDictionary(key: cyclingDefaultGoalHistoryKey),
            mergeScalar(key: cyclingStreakModeKey)
        ].contains(true)
        // Deletions first: merging the races relies on the complete list.
        mergeStringSet(key: deletedRacesKey)
        let racesChanged = mergeRaces(key: racesKey)
        let sessionsChanged = mergeDictionary(key: TrainingPlanManager.sessionsKey)
        let settingsChanged = settingKeys.map { mergeScalar(key: $0) }.contains(true)

        if cloudNeedsSynchronization {
            Self.store.synchronize()
        }

        // Reload only models whose local backing data actually changed. This
        // avoids invalidating unrelated SwiftUI views after every cloud event.
        if dayTypesChanged { dayTypeManager?.reload() }
        if runningGoalsChanged { weeklyGoalManager?.reload() }
        if cyclingGoalsChanged { cyclingWeeklyGoalManager?.reload() }
        if racesChanged { raceManager?.reload() }
        if sessionsChanged { trainingPlanManager?.reload() }
        if settingsChanged { settingsManager?.reload() }
    }

    // MARK: - Merge Helpers

    /// Union two `[String: Any]` dictionaries, cloud values winning on conflict,
    /// and write the result back to both stores.
    @discardableResult
    private func mergeDictionary(key: String) -> Bool {
        let local = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        let cloud = Self.store.dictionary(forKey: key) ?? [:]
        guard !local.isEmpty || !cloud.isEmpty else { return false }

        var merged = local
        for (k, v) in cloud { merged[k] = v }

        let localChanged = !(local as NSDictionary).isEqual(to: merged)
        if localChanged {
            UserDefaults.standard.set(merged, forKey: key)
        }
        if !(cloud as NSDictionary).isEqual(to: merged) {
            Self.store.set(merged, forKey: key)
            cloudNeedsSynchronization = true
        }
        return localChanged
    }

    /// Union two string arrays (treated as sets) and write the result to both.
    @discardableResult
    private func mergeStringSet(key: String) -> Bool {
        let local = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let cloud = Set((Self.store.array(forKey: key) as? [String]) ?? [])
        guard !local.isEmpty || !cloud.isEmpty else { return false }

        let merged = local.union(cloud)
        if local != merged {
            UserDefaults.standard.set(merged.sorted(), forKey: key)
        }
        if cloud != merged {
            Self.store.set(merged.sorted(), forKey: key)
            cloudNeedsSynchronization = true
        }
        return local != merged
    }

    /// Merge encoded races by `id`, leaving out deleted ones.
    @discardableResult
    private func mergeRaces(key: String) -> Bool {
        let decoder = JSONDecoder()
        let local = UserDefaults.standard.data(forKey: key)
            .flatMap { try? decoder.decode([Race].self, from: $0) } ?? []
        let cloud = Self.store.data(forKey: key)
            .flatMap { try? decoder.decode([Race].self, from: $0) } ?? []
        guard !local.isEmpty || !cloud.isEmpty else { return false }

        let deleted = Set(UserDefaults.standard.stringArray(forKey: deletedRacesKey) ?? [])
        let merged = Self.mergedRaces(local: local, cloud: cloud, deleted: deleted)

        let localChanged = local != merged
        let cloudChanged = cloud != merged
        if (localChanged || cloudChanged), let data = try? JSONEncoder().encode(merged) {
            if localChanged {
                UserDefaults.standard.set(data, forKey: key)
            }
            if cloudChanged {
                Self.store.set(data, forKey: key)
                cloudNeedsSynchronization = true
            }
        }
        return localChanged
    }

    /// Union by `id`, cloud entries winning on conflict, without deleted races.
    static func mergedRaces(local: [Race], cloud: [Race], deleted: Set<String>) -> [Race] {
        var byId: [UUID: Race] = [:]
        for race in local { byId[race.id] = race }
        for race in cloud { byId[race.id] = race }
        return byId.values
            .filter { !deleted.contains($0.id.uuidString) }
            .sorted { $0.date < $1.date }
    }

    /// For a scalar value, take the cloud value if present, otherwise push the
    /// local value up so a first-time device seeds the cloud.
    @discardableResult
    private func mergeScalar(key: String) -> Bool {
        if let cloudValue = Self.store.object(forKey: key) {
            let localValue = UserDefaults.standard.object(forKey: key)
            guard !propertyListValuesEqual(localValue, cloudValue) else { return false }
            UserDefaults.standard.set(cloudValue, forKey: key)
            return true
        } else if let localValue = UserDefaults.standard.object(forKey: key) {
            Self.store.set(localValue, forKey: key)
            cloudNeedsSynchronization = true
        }
        return false
    }

    private func propertyListValuesEqual(_ lhs: Any?, _ rhs: Any?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (lhs as NSObject, rhs as NSObject):
            return lhs.isEqual(rhs)
        default:
            return false
        }
    }
}
