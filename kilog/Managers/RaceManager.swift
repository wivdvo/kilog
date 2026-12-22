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
    
    init(id: UUID = UUID(), name: String, date: Date) {
        self.id = id
        self.name = name
        self.date = date
    }
}

// MARK: - Race Manager

@MainActor
@Observable
final class RaceManager {
    private(set) var races: [Race] = []
    
    private let userDefaultsKey = "races_v1"
    // Ids of deleted races, synced so that no device brings them back.
    private let deletedRacesKey = "deletedRaces_v1"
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
    
    func addRace(name: String, date: Date) {
        guard races.count < Self.maxRaces else { return }
        let race = Race(name: name, date: date)
        races.append(race)
        races.sort { $0.date < $1.date }
        saveToUserDefaults()
    }
    
    func removeRace(_ race: Race) {
        races.removeAll { $0.id == race.id }
        let deleted = (UserDefaults.standard.stringArray(forKey: deletedRacesKey) ?? []) + [race.id.uuidString]
        UserDefaults.standard.set(deleted, forKey: deletedRacesKey)
        CloudSyncManager.store.set(deleted, forKey: deletedRacesKey)
        saveToUserDefaults()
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

    private func loadFromUserDefaults() {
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
