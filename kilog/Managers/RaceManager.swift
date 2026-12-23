//
//  RaceManager.swift
//  kilog
//

import Foundation
import Observation

// MARK: - Race Model

struct Race: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var date: Date
    // Optional, so races saved before these existed still load.
    var distanceKm: Double?
    var targetSeconds: Int?
    
    init(id: UUID = UUID(), name: String, date: Date, distanceKm: Double? = nil, targetSeconds: Int? = nil) {
        self.id = id
        self.name = name
        self.date = date
        self.distanceKm = distanceKm
        self.targetSeconds = targetSeconds
    }
}

// MARK: - Race Manager

@MainActor
@Observable
final class RaceManager {
    private(set) var races: [Race] = []
    // Results the user picked or typed in, by race. App Review guideline 5.1.3
    // forbids health information in iCloud, so these stay on this device.
    private(set) var resultChoices: [UUID: RaceResultChoice] = [:]
    
    private let userDefaultsKey = "races_v1"
    // Ids of deleted races, synced so that no device brings them back.
    private let deletedRacesKey = "deletedRaces_v1"
    private let resultChoicesKey = "raceResultChoices_v1"
    static let maxRaces = 50
    
    init() {
        loadFromUserDefaults()
    }

    // MARK: Public API

    var upcomingRaces: [Race] {
        let today = Calendar.current.startOfDay(for: Date())
        return races.filter { Calendar.current.startOfDay(for: $0.date) >= today }
    }

    var pastRaces: [Race] {
        let today = Calendar.current.startOfDay(for: Date())
        return races.filter { Calendar.current.startOfDay(for: $0.date) < today }
    }

    var soonestUpcomingRace: Race? {
        let today = Calendar.current.startOfDay(for: Date())
        return races.first { Calendar.current.startOfDay(for: $0.date) >= today }
    }
    
    /// The start of each race day, except for races marked as having no result.
    var raceDays: Set<Date> {
        Set(races.filter { resultChoices[$0.id] != .noResult }.map { Calendar.current.startOfDay(for: $0.date) })
    }

    /// Races grouped by year, newest first.
    static func byYear(_ races: [Race]) -> [(year: Int, races: [Race])] {
        Dictionary(grouping: races) { Calendar.current.component(.year, from: $0.date) }
            .sorted { $0.key > $1.key }
            .map { (year: $0.key, races: $0.value.sorted { $0.date > $1.date }) }
    }
    
    func addRace(_ race: Race) {
        guard races.count < Self.maxRaces else { return }
        races.append(race)
        races.sort { $0.date < $1.date }
        saveToUserDefaults()
    }

    func updateRace(_ race: Race) {
        guard let index = races.firstIndex(where: { $0.id == race.id }) else { return }
        races[index] = race
        races.sort { $0.date < $1.date }
        saveToUserDefaults()
    }

    /// Nil goes back to the automatic result.
    func setResultChoice(_ choice: RaceResultChoice?, for race: Race) {
        resultChoices[race.id] = choice
        saveResultChoices()
    }
    
    func removeRace(_ race: Race) {
        races.removeAll { $0.id == race.id }
        let deleted = (UserDefaults.standard.stringArray(forKey: deletedRacesKey) ?? []) + [race.id.uuidString]
        UserDefaults.standard.set(deleted, forKey: deletedRacesKey)
        CloudSyncManager.store.set(deleted, forKey: deletedRacesKey)
        saveToUserDefaults()
        if resultChoices.removeValue(forKey: race.id) != nil { saveResultChoices() }
    }
    
    func daysUntil(_ race: Race) -> Int {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        let startOfRaceDay = calendar.startOfDay(for: race.date)
        let components = calendar.dateComponents([.day], from: startOfToday, to: startOfRaceDay)
        return components.day ?? 0
    }

    func countdownText(for race: Race) -> String {
        Self.countdownText(days: daysUntil(race))
    }

    /// The countdown every screen shows: days for two weeks, then whole weeks.
    static func countdownText(days: Int) -> String {
        switch days {
        case 0: return "Race Day!"
        case 1: return "1 day"
        case ...14: return "\(days) days"
        default: return "\(days / 7) weeks"
        }
    }
    
    func refresh() {
        // Reassigning the observed `races` array nudges SwiftUI to re-evaluate
        // date-relative countdowns when the app returns to the foreground.
        races = races
    }

    func isPast(_ race: Race) -> Bool {
        Calendar.current.startOfDay(for: race.date) < Calendar.current.startOfDay(for: Date())
    }
    
    // MARK: Persistence
    
    /// Reload races from local defaults (after an iCloud sync merge).
    func reload() {
        loadFromUserDefaults()
    }

    private func saveToUserDefaults() {
        if let data = try? JSONEncoder().encode(races) {
            UserDefaults.standard.set(data, forKey: userDefaultsKey)
            CloudSyncManager.store.set(data, forKey: userDefaultsKey)
        }
    }

    private func saveResultChoices() {
        UserDefaults.standard.set(try? JSONEncoder().encode(resultChoices), forKey: resultChoicesKey)
    }

    private func loadFromUserDefaults() {
        if let data = UserDefaults.standard.data(forKey: resultChoicesKey),
           let decoded = try? JSONDecoder().decode([UUID: RaceResultChoice].self, from: data) {
            resultChoices = decoded
        }

        if let data = UserDefaults.standard.data(forKey: userDefaultsKey),
           let decoded = try? JSONDecoder().decode([Race].self, from: data) {
            races = decoded.sorted { $0.date < $1.date }
            return
        }
        
        // Migrate from old single race date
        if let oldRaceDate = UserDefaults.standard.object(forKey: "raceDate") as? Date {
            let calendar = Calendar.current
            let startOfToday = calendar.startOfDay(for: Date())
            if calendar.startOfDay(for: oldRaceDate) >= startOfToday {
                races = [Race(name: "Race", date: oldRaceDate)]
                saveToUserDefaults()
            }
            UserDefaults.standard.removeObject(forKey: "raceDate")
        }
    }
}
