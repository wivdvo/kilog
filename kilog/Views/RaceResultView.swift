//
//  RaceResultView.swift
//  kilog
//

import SwiftUI

// MARK: - Race Result View

/// A race that has been run: its time against the target, and which run of that
/// day it comes from.
struct RaceResultView: View {
    var raceManager: RaceManager
    let original: Race
    let workouts: [WorkoutSummary]
    let isLoading: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var choice: RaceResultChoice?
    @State private var officialTime: TimeInput
    @State private var isEditing = false
    @ScaledMetric(relativeTo: .largeTitle) private var timeSize = 48

    init(raceManager: RaceManager, original: Race, workouts: [WorkoutSummary], isLoading: Bool) {
        self.raceManager = raceManager
        self.original = original
        self.workouts = workouts
        self.isLoading = isLoading
        let choice = raceManager.resultChoices[original.id]
        _choice = State(initialValue: choice)
        if case .official(let seconds) = choice {
            _officialTime = State(initialValue: TimeInput(seconds: seconds))
        } else {
            _officialTime = State(initialValue: TimeInput())
        }
    }

    // The race can be edited from here.
    private var race: Race {
        raceManager.races.first { $0.id == original.id } ?? original
    }

    private var isOfficial: Bool {
        if case .official = choice { return true }
        return false
    }

    var body: some View {
        let race = race
        let runs = race.runs(in: workouts)
        let selected = race.effectiveChoice(choice, runs: runs)

        NavigationStack {
            Form {
                Section {
                    summary(of: race, result: race.result(choice: choice, runs: runs))
                }

                Section("Result From") {
                    ForEach(runs) { run in
                        option(isSelected: selected == .run(run.id)) {
                            choice = .run(run.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Run at \(run.start.formatted(date: .omitted, time: .shortened))")
                                Text(String(format: "%.2f km", run.distanceKm))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(PaceCalculator.format(run.duration))
                                .monospacedDigit()
                        }
                    }
                    if runs.isEmpty {
                        Text(isLoading ? "Loading runs…" : "No runs on this day in Apple Health")
                            .foregroundStyle(.secondary)
                    }
                    option(isSelected: isOfficial) {
                        choice = .official(seconds: officialTime.total ?? 0)
                    } label: {
                        Text("Official Time")
                        Spacer()
                    }
                    if isOfficial {
                        LabeledContent("Time") {
                            TimeFields(time: $officialTime)
                        }
                    }
                    option(isSelected: selected == .noResult) {
                        choice = .noResult
                    } label: {
                        Text("No Result")
                        Spacer()
                    }
                }

                Section {
                    Button("Edit Race") { isEditing = true }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            // The keyboard stops at the text of a field, so this keeps the panel
            // around the official time clear of it.
            .safeAreaPadding(.bottom, 16)
            .onChange(of: officialTime) { _, time in
                if isOfficial { choice = .official(seconds: time.total ?? 0) }
            }
            .navigationTitle(race.name)
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .appBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if choice != raceManager.resultChoices[race.id] {
                            raceManager.setResultChoice(choice, for: race)
                        }
                        dismiss()
                    }
                    .disabled(choice == .official(seconds: 0))
                }
            }
            .sheet(isPresented: $isEditing) {
                RaceEditor(raceManager: raceManager, race: race)
            }
        }
    }

    private func summary(of race: Race, result: RaceResult?) -> some View {
        let seconds = result.map(\.seconds) ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            Text([race.date.formatted(date: .abbreviated, time: .omitted), race.distanceLabel]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(seconds > 0 ? PaceCalculator.format(Double(seconds)) : "--:--")
                .font(.system(size: timeSize, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let result, seconds > 0 {
                ResultNote(race: race, result: result)
            } else {
                Text("No result")
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if seconds > 0, let pace = result?.pace {
                    tile("Pace", PaceCalculator.format(pace) + " /km")
                }
                if let target = race.targetSeconds {
                    tile("Target", PaceCalculator.format(Double(target)))
                }
                if let targetPace = race.targetPace {
                    tile("Target Pace", PaceCalculator.format(targetPace) + " /km")
                }
            }
            .padding(.top, 8)
        }
        .padding(.vertical, 4)
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .insetPanel()
    }

    private func option(isSelected: Bool, action: @escaping () -> Void,
                        @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                label()
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .opacity(isSelected ? 1 : 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
