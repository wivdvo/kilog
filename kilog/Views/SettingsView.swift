//
//  SettingsView.swift
//  kilog
//

import SwiftUI

// MARK: - Settings View

struct SettingsView: View {
    @Bindable var settingsManager: SettingsManager
    var weeklyGoalManager: WeeklyGoalManager
    var cyclingWeeklyGoalManager: WeeklyGoalManager
    var healthKitManager: HealthKitManager
    @State private var showCopiedConfirmation = false
    // The default goal being edited, if any.
    @FocusState private var focusedGoal: ActivityMode?

    // Binding into the manager's optional default goal. NumberField isolates the
    // per-keystroke work, so it's safe to write straight through here; it only
    // fires on commit (focus loss), not on every character.
    private var defaultGoalBinding: Binding<Double?> {
        Binding(
            get: { weeklyGoalManager.defaultWeeklyGoal },
            set: { weeklyGoalManager.defaultWeeklyGoal = $0 }
        )
    }

    private var cyclingDefaultGoalBinding: Binding<Double?> {
        Binding(
            get: { cyclingWeeklyGoalManager.defaultWeeklyGoal },
            set: { cyclingWeeklyGoalManager.defaultWeeklyGoal = $0 }
        )
    }

    // Toggling the streak mode changes which goal weeks are assessed against, so
    // re-assess completed weeks immediately to refresh the streak.
    private var streakDefaultOnlyBinding: Binding<Bool> {
        Binding(
            get: { weeklyGoalManager.streakUsesDefaultGoalOnly },
            set: {
                weeklyGoalManager.streakUsesDefaultGoalOnly = $0
                weeklyGoalManager.assessCompletedWeeks(
                    weeklyMileage: healthKitManager.weeklyMileage
                )
            }
        )
    }

    private var cyclingStreakDefaultOnlyBinding: Binding<Bool> {
        Binding(
            get: { cyclingWeeklyGoalManager.streakUsesDefaultGoalOnly },
            set: {
                cyclingWeeklyGoalManager.streakUsesDefaultGoalOnly = $0
                cyclingWeeklyGoalManager.assessCompletedWeeks(
                    weeklyMileage: healthKitManager.cyclingWeeklyMileage
                )
            }
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if settingsManager.includeRunning {
                        HStack {
                            // Label the field by activity only when both are shown.
                            Text(settingsManager.includeCycling ? "Running" : "Default Weekly Goal")
                            Spacer()
                            NumberField(placeholder: "None", value: defaultGoalBinding) {
                                weeklyGoalManager.assessCompletedWeeks(
                                    weeklyMileage: healthKitManager.weeklyMileage
                                )
                            }
                            .focused($focusedGoal, equals: .run)
                            .frame(width: 100)
                            Text("km")
                                .foregroundStyle(.secondary)
                        }
                        .listRowBackground(Color.cardFill)
                    }

                    if settingsManager.includeCycling {
                        HStack {
                            Text(settingsManager.includeRunning ? "Cycling" : "Default Weekly Goal")
                            Spacer()
                            NumberField(placeholder: "None", value: cyclingDefaultGoalBinding) {
                                cyclingWeeklyGoalManager.assessCompletedWeeks(
                                    weeklyMileage: healthKitManager.cyclingWeeklyMileage
                                )
                            }
                            .focused($focusedGoal, equals: .bike)
                            .frame(width: 100)
                            Text("km")
                                .foregroundStyle(.secondary)
                        }
                        .listRowBackground(Color.cardFill)
                    }

                    if settingsManager.includeRunning {
                        Toggle(
                            settingsManager.includeCycling ? "Running Streak Uses Default" : "Streak Uses Default Goal",
                            isOn: streakDefaultOnlyBinding
                        )
                        .listRowBackground(Color.cardFill)
                    }

                    if settingsManager.includeCycling {
                        Toggle(
                            settingsManager.includeRunning ? "Cycling Streak Uses Default" : "Streak Uses Default Goal",
                            isOn: cyclingStreakDefaultOnlyBinding
                        )
                        .listRowBackground(Color.cardFill)
                    }
                } header: {
                    Text("Default Weekly Goal")
                } footer: {
                    Text("Optional. Applied to any week where you haven't set a specific goal. You'll still be reminded to set a goal for the current week. When Streak Uses Default Goal is on, your streak counts weeks that met the default goal, ignoring per-week goals.")
                }

                Section {
                    Toggle("Hide Met Goal Markers", isOn: $settingsManager.hideGoalMarkersWhenMet)
                        .listRowBackground(Color.cardFill)
                } header: {
                    Text("Display")
                } footer: {
                    Text("When hide met goal markers is on, goal diamonds are only shown when the goal exceeds actual distance.")
                }

                Section {
                    Toggle("Running", isOn: $settingsManager.includeRunning)
                        .listRowBackground(Color.cardFill)
                    Toggle("Cycling", isOn: $settingsManager.includeCycling)
                        .listRowBackground(Color.cardFill)
                } header: {
                    Text("Activities")
                } footer: {
                    Text("Choose which activities to track. When both are on, a Run / Bike switcher appears on the Overview.")
                }

                Section {
                    Toggle("Include Hiking", isOn: $settingsManager.includeHiking)
                        .listRowBackground(Color.cardFill)
                        .disabled(!settingsManager.includeRunning)
                    Toggle("Include Walking", isOn: $settingsManager.includeWalking)
                        .listRowBackground(Color.cardFill)
                        .disabled(!settingsManager.includeRunning)
                } header: {
                    Text("Data Sources")
                } footer: {
                    Text("When Include Hiking is on, hiking distance is added to your running totals. Days that were mostly hiking are automatically marked with the hike shape, unless you've set the day's type yourself. When Include Walking is on, walking distance is added to your running totals too.")
                }

                Section {
                    Button(showCopiedConfirmation ? "Copied!" : "Copy Weekly Summary") {
                        copyWeeklySummary()
                    }
                    .listRowBackground(Color.cardFill)
                } header: {
                    Text("Export")
                } footer: {
                    Text("Copies your running distance for the last 16 weeks to the clipboard in a plain text format that's handy for pasting into AI chatbots.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .appBackground()
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                if focusedGoal != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { focusedGoal = nil }
                    }
                }
            }
        }
    }

    private func copyWeeklySummary() {
        let weeks = healthKitManager.weeklyMileage // chronological order (oldest first)
        guard !weeks.isEmpty else { return }

        let formatter = DateFormatter()
        formatter.dateFormat = "dd-MMM"

        var lines: [String] = []
        // Iterate newest to oldest
        for (index, week) in weeks.reversed().enumerated() {
            let distance = String(format: "%.1f km", week.distanceInKm)
            switch index {
            case 0:
                lines.append("this week: \(distance)")
            case 1:
                lines.append("last week: \(distance)")
            default:
                let label = formatter.string(from: week.weekStartDate)
                lines.append("\(label): \(distance)")
            }
        }

        UIPasteboard.general.string = lines.joined(separator: "\n")
        showCopiedConfirmation = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            showCopiedConfirmation = false
        }
    }
}
