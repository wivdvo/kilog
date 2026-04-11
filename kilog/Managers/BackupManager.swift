//
//  BackupManager.swift
//  kilog
//

import SwiftUI
import Combine

// MARK: - Backup Data Model

struct BackupData: Codable {
    var dayTypes: [String: String]
    var weeklyGoals: [String: Double]
    var completedWeeks: [String]?
    var races: [Race]
    var settings: BackupSettings
    var backupDate: Date

    struct BackupSettings: Codable {
        var chartLineColor: [Float]
        var goalDotColor: [Float]
        var normalRunColor: [Float]
        var workoutColor: [Float]
        var raceColor: [Float]
        var hikeColor: [Float]
        var useUniformShapes: Bool
        var includeHiking: Bool
    }
}

// MARK: - Backup Manager

@MainActor
class BackupManager: ObservableObject {
    @Published var isBackupEnabled: Bool = false
    @Published var lastBackupDate: Date?
    @Published var backupFolderName: String?

    private let bookmarkKey = "backup_folderBookmark"
    private let lastBackupDateKey = "backup_lastDate"
    private let backupFileName = "kilog_backup.json"

    init() {
        loadState()
    }

    // MARK: - Folder Selection

    func setBackupFolder(url: URL) {
        guard url.startAccessingSecurityScopedResource() else { return }
        defer { url.stopAccessingSecurityScopedResource() }

        do {
            let bookmark = try url.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
            isBackupEnabled = true
            backupFolderName = url.lastPathComponent
        } catch {
            print("Failed to create bookmark: \(error)")
        }
    }

    func disableBackup() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: lastBackupDateKey)
        isBackupEnabled = false
        lastBackupDate = nil
        backupFolderName = nil
    }

    // MARK: - Backup

    func performBackup(
        dayTypeManager: DayTypeManager,
        weeklyGoalManager: WeeklyGoalManager,
        raceManager: RaceManager,
        settingsManager: SettingsManager
    ) {
        guard let folderURL = resolveBookmark() else { return }
        guard folderURL.startAccessingSecurityScopedResource() else { return }
        defer { folderURL.stopAccessingSecurityScopedResource() }

        let backup = BackupData(
            dayTypes: dayTypeManager.dayTypes.mapValues { $0.rawValue },
            weeklyGoals: weeklyGoalManager.weeklyGoals,
            completedWeeks: Array(weeklyGoalManager.completedWeeks),
            races: raceManager.races,
            settings: BackupData.BackupSettings(
                chartLineColor: resolveColor(settingsManager.chartLineColor),
                goalDotColor: resolveColor(settingsManager.goalDotColor),
                normalRunColor: resolveColor(settingsManager.normalRunColor),
                workoutColor: resolveColor(settingsManager.workoutColor),
                raceColor: resolveColor(settingsManager.raceColor),
                hikeColor: resolveColor(settingsManager.hikeColor),
                useUniformShapes: settingsManager.useUniformShapes,
                includeHiking: settingsManager.includeHiking
            ),
            backupDate: Date()
        )

        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = .prettyPrinted
            let data = try encoder.encode(backup)
            let fileURL = folderURL.appendingPathComponent(backupFileName)
            try data.write(to: fileURL)
            lastBackupDate = Date()
            UserDefaults.standard.set(lastBackupDate, forKey: lastBackupDateKey)
        } catch {
            print("Backup failed: \(error)")
        }
    }

    // MARK: - Restore

    func restoreFromFile(
        url: URL,
        dayTypeManager: DayTypeManager,
        weeklyGoalManager: WeeklyGoalManager,
        raceManager: RaceManager,
        settingsManager: SettingsManager
    ) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(BackupData.self, from: data)

        // Restore day types
        let restoredDayTypes = backup.dayTypes.compactMapValues { DayType(rawValue: $0) }
        for (key, value) in restoredDayTypes {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            if let date = formatter.date(from: key) {
                dayTypeManager.setDayType(for: date, type: value)
            }
        }

        // Restore weekly goals
        for (key, value) in backup.weeklyGoals {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            if let date = formatter.date(from: key) {
                weeklyGoalManager.setGoal(for: date, goal: value)
            }
        }

        // Restore completed weeks
        if let weeks = backup.completedWeeks {
            weeklyGoalManager.restoreCompletedWeeks(weeks)
        }

        // Restore races
        for race in backup.races {
            raceManager.addRace(name: race.name, date: race.date)
        }

        // Restore settings
        let s = backup.settings
        settingsManager.chartLineColor = colorFromComponents(s.chartLineColor)
        settingsManager.goalDotColor = colorFromComponents(s.goalDotColor)
        settingsManager.normalRunColor = colorFromComponents(s.normalRunColor)
        settingsManager.workoutColor = colorFromComponents(s.workoutColor)
        settingsManager.raceColor = colorFromComponents(s.raceColor)
        settingsManager.hikeColor = colorFromComponents(s.hikeColor)
        settingsManager.useUniformShapes = s.useUniformShapes
        settingsManager.includeHiking = s.includeHiking
    }

    // MARK: - Helpers

    private func loadState() {
        if let bookmark = UserDefaults.standard.data(forKey: bookmarkKey),
           let url = resolveBookmarkData(bookmark) {
            isBackupEnabled = true
            backupFolderName = url.lastPathComponent
        }
        lastBackupDate = UserDefaults.standard.object(forKey: lastBackupDateKey) as? Date
    }

    private func resolveBookmark() -> URL? {
        guard let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        return resolveBookmarkData(bookmark)
    }

    private func resolveBookmarkData(_ data: Data) -> URL? {
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale) else {
            return nil
        }
        if isStale {
            if url.startAccessingSecurityScopedResource() {
                defer { url.stopAccessingSecurityScopedResource() }
                if let newBookmark = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) {
                    UserDefaults.standard.set(newBookmark, forKey: bookmarkKey)
                }
            }
        }
        return url
    }

    private func resolveColor(_ color: Color) -> [Float] {
        let resolved = color.resolve(in: EnvironmentValues())
        return [resolved.red, resolved.green, resolved.blue, resolved.opacity]
    }

    private func colorFromComponents(_ c: [Float]) -> Color {
        guard c.count >= 4 else { return .white }
        return Color(red: Double(c[0]), green: Double(c[1]), blue: Double(c[2]), opacity: Double(c[3]))
    }
}
