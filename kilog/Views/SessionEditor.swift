//
//  SessionEditor.swift
//  kilog
//

import SwiftUI

// MARK: - Session Editor

/// Plans a day, or changes what is planned. Everything is optional; saving an
/// empty session removes it.
struct SessionEditor: View {
    var planManager: TrainingPlanManager
    let day: Date
    /// The week's totals with the edited session in it.
    let weekTotals: (PlannedSession) -> TrainingPlan.WeekTotals
    let onMove: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var distance: String
    @State private var pace: TimeInput
    @State private var note: String
    private let isNew: Bool

    init(planManager: TrainingPlanManager, day: Date,
         weekTotals: @escaping (PlannedSession) -> TrainingPlan.WeekTotals, onMove: @escaping () -> Void) {
        self.planManager = planManager
        self.day = day
        self.weekTotals = weekTotals
        self.onMove = onMove
        let session = planManager.sessions[day]
        isNew = session == nil
        _distance = State(initialValue: session?.distanceKm.map { String(format: "%g", $0) } ?? "")
        _pace = State(initialValue: TimeInput(seconds: session?.pace))
        _note = State(initialValue: session?.note ?? "")
    }

    private var edited: PlannedSession {
        PlannedSession(distanceKm: PaceCalculator.distance(from: distance).map { min($0, 500) }, pace: pace.total,
                       note: note.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        let totals = weekTotals(edited)
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Distance") {
                        HStack(spacing: 4) {
                            TextField("Optional", text: $distance)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .foregroundStyle(.primary)
                                .accessibilityLabel("Distance in kilometers")
                            Text("km")
                        }
                    }
                    LabeledContent("Pace") {
                        HStack(spacing: 4) {
                            TimeFields(time: $pace, showsHours: false)
                            Text("/km")
                        }
                    }
                    TextField("Note", text: $note, axis: .vertical)
                        .lineLimit(1...5)
                } footer: {
                    Text("Everything is optional.")
                }

                Section {
                    LabeledContent("Week with planned runs") {
                        Text(PlannedSession.text(km: totals.total)
                             + (totals.goal.map { " of \(PlannedSession.text(km: $0))" } ?? "") + " km")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(totals.reachesGoal ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    }
                }

                if !isNew {
                    Section {
                        Button("Move to Another Day") {
                            save()
                            // An emptied session is removed, so there is nothing to move.
                            if !edited.isEmpty { onMove() }
                            dismiss()
                        }
                        Button("Remove", role: .destructive) {
                            planManager.setSession(nil, on: day)
                            dismiss()
                        }
                        .tint(.red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            // Short, to fit between the buttons on a small screen with large text.
            .navigationTitle(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .appBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") {
                        save()
                        dismiss()
                    }
                    .disabled(isNew && edited.isEmpty)
                }
            }
        }
    }

    private func save() {
        planManager.setSession(edited, on: day)
    }
}
