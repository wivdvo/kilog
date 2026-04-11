//
//  RaceView.swift
//  kilog
//

import SwiftUI

// MARK: - Race View

struct RaceView: View {
    @ObservedObject var raceManager: RaceManager
    @State private var showingAddRace = false
    
    private func countdownText(for race: Race) -> String {
        let days = raceManager.daysUntil(race)
        if days == 0 {
            return "Race Day!"
        } else if days == 1 {
            return "1 day"
        } else if days <= 14 {
            return "\(days) days"
        } else {
            let weeks = days / 7
            if weeks <= 16 {
                return weeks == 1 ? "1 week" : "\(weeks) weeks"
            }
            else {
                let months = days / 30
                if months == 1 {
                    return "1 month"
                } else {
                    return "\(months) months"
                }
            }
        }
    }
    
    var body: some View {
        NavigationStack {
            Group {
                if raceManager.races.isEmpty {
                    ContentUnavailableView(
                        "No Races",
                        systemImage: "flag.fill",
                        description: Text("Add an upcoming race to track your countdown.")
                    )
                } else {
                    List {
                        let upcoming = raceManager.upcomingRaces.sorted { $0.date < $1.date }
                        let past = raceManager.pastRaces.sorted { $0.date > $1.date }

                        if !upcoming.isEmpty {
                            Section("Upcoming") {
                                ForEach(upcoming) { race in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(race.name)
                                                .font(.body)
                                            Text(race.date, style: .date)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(countdownText(for: race))
                                            .font(.subheadline)
                                            .foregroundStyle(.blue)
                                    }
                                    .listRowBackground(Color(white: 0.18))
                                }
                                .onDelete { indexSet in
                                    for index in indexSet {
                                        raceManager.removeRace(upcoming[index])
                                    }
                                }
                            }
                        }

                        if !past.isEmpty {
                            Section("Past") {
                                ForEach(past) { race in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(race.name)
                                                .font(.body)
                                            Text(race.date, style: .date)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .listRowBackground(Color(white: 0.18))
                                }
                                .onDelete { indexSet in
                                    for index in indexSet {
                                        raceManager.removeRace(past[index])
                                    }
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Races")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(white: 0.12))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingAddRace = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(raceManager.races.count >= RaceManager.maxRaces)
                }
            }
            .sheet(isPresented: $showingAddRace) {
                AddRaceView(raceManager: raceManager, isPresented: $showingAddRace)
            }
        }
    }
}

// MARK: - Add Race View

struct AddRaceView: View {
    @ObservedObject var raceManager: RaceManager
    @Binding var isPresented: Bool
    @State private var raceName = ""
    @State private var raceDate = Date()
    
    var body: some View {
        NavigationStack {
            Form {
                TextField("Race Name", text: $raceName)
                    .listRowBackground(Color(white: 0.18))
                
                DatePicker("Date", selection: $raceDate, in: Date()..., displayedComponents: .date)
                    .listRowBackground(Color(white: 0.18))
            }
            .navigationTitle("Add Race")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(Color(white: 0.12))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let name = raceName.trimmingCharacters(in: .whitespacesAndNewlines)
                        raceManager.addRace(name: name.isEmpty ? "Race" : name, date: raceDate)
                        isPresented = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
