//
//  RaceEditor.swift
//  kilog
//

import SwiftUI

extension Race {
    /// "Half Marathon", "15 km", or nil without a distance.
    var distanceLabel: String? {
        distanceKm.map { PaceCalculatorView.RaceDistance(km: $0).label }
    }
}

// MARK: - Race Editor

/// Adds a race, or edits `race`. Distance and target are optional.
struct RaceEditor: View {
    private enum DistanceChoice: Hashable {
        case none
        case listed(PaceCalculatorView.RaceDistance)
        case other
    }

    var raceManager: RaceManager
    let race: Race?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var date: Date
    @State private var distance: DistanceChoice
    @State private var otherDistance = ""
    @State private var target: TimeInput
    private let distances: [PaceCalculatorView.RaceDistance]

    init(raceManager: RaceManager, race: Race?) {
        self.raceManager = raceManager
        self.race = race
        _name = State(initialValue: race?.name ?? "")
        _date = State(initialValue: race?.date ?? Date())
        let current = race?.distanceKm.map { PaceCalculatorView.RaceDistance(km: $0) }
        _distance = State(initialValue: current.map { .listed($0) } ?? .none)
        _target = State(initialValue: TimeInput(seconds: race?.targetSeconds))

        // The pace calculator's list, plus this race's own distance.
        var distances = PaceCalculatorView.RaceDistance.standard
        let custom = PaceCalculatorView.savedCustomDistances.map { PaceCalculatorView.RaceDistance(km: $0) }
        for distance in custom + [current].compactMap({ $0 }) where !distances.contains(distance) {
            distances.append(distance)
        }
        self.distances = distances
    }

    private var distanceKm: Double? {
        switch distance {
        case .none: return nil
        case .listed(let distance): return distance.distanceKm
        case .other: return PaceCalculator.distance(from: otherDistance)
        }
    }

    private var edited: Race {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Race(id: race?.id ?? UUID(), name: name.isEmpty ? "Race" : name, date: date,
                    distanceKm: distanceKm, targetSeconds: target.total)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Race Name", text: $name)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }

                Section {
                    Picker("Distance", selection: $distance) {
                        Text("None").tag(DistanceChoice.none)
                        ForEach(distances, id: \.self) { distance in
                            Text(distance.label).tag(DistanceChoice.listed(distance))
                        }
                        Text("Other…").tag(DistanceChoice.other)
                    }
                    if distance == .other {
                        LabeledContent("Kilometers") {
                            TextField("km", text: $otherDistance)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    LabeledContent("Target") {
                        TimeFields(time: $target)
                    }
                    LabeledContent("Pace Needed") {
                        Text((edited.targetPace.map { PaceCalculator.format($0) } ?? "--:--") + " /km")
                            .font(.title2.monospacedDigit())
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                    }
                } footer: {
                    Text("Distance and target are optional.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(race == nil ? "Add Race" : "Edit Race")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .appBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(race == nil ? "Add" : "Save") {
                        if race == nil {
                            raceManager.addRace(edited)
                        } else {
                            raceManager.updateRace(edited)
                        }
                        dismiss()
                    }
                    .disabled(distance == .other && distanceKm == nil)
                }
            }
        }
    }
}

// MARK: - Time Fields

/// Number fields for hours, minutes and seconds. A pace has no hours.
struct TimeFields: View {
    @Binding var time: TimeInput
    var showsHours = true
    @ScaledMetric(relativeTo: .body) private var fieldWidth = 36

    var body: some View {
        HStack(spacing: 4) {
            if showsHours {
                field("h", label: "Hours", text: $time.hours)
                colon
            }
            field("min", label: "Minutes", text: $time.minutes)
            colon
            field("sec", label: "Seconds", text: $time.seconds)
        }
    }

    private var colon: some View {
        Text(":")
            .fixedSize()
            .foregroundStyle(.secondary)
    }

    private func field(_ placeholder: String, label: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .foregroundStyle(.primary)
            .frame(width: fieldWidth)
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
            .insetPanel()
            .accessibilityLabel(label)
            // Values above 59 carry over, so 90 minutes counts as 1:30:00.
            .onChange(of: text.wrappedValue) { _, value in
                let digits = String(value.filter(\.isNumber).prefix(3))
                if digits != value { text.wrappedValue = digits }
            }
    }
}
