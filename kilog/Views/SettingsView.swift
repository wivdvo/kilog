//
//  SettingsView.swift
//  kilog
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Settings View

struct SettingsView: View {
    @ObservedObject var settingsManager: SettingsManager
    @ObservedObject var backupManager: BackupManager
    @ObservedObject var dayTypeManager: DayTypeManager
    @ObservedObject var weeklyGoalManager: WeeklyGoalManager
    @ObservedObject var raceManager: RaceManager
    @ObservedObject var healthKitManager: HealthKitManager
    @AppStorage("hasClosedGoalBanner") private var hasClosedGoalBanner = false
    @State private var showFolderPicker = false
    @State private var showRestorePicker = false
    @State private var showRestoreAlert = false
    @State private var restoreError: String?
    @State private var showCopiedConfirmation = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        ColorSettingsView(settingsManager: settingsManager)
                    } label: {
                        HStack {
                            Text("Colors")
                            Spacer()
                            HStack(spacing: 4) {
                                Circle().fill(settingsManager.primaryColor).frame(width: 12, height: 12)
                                Circle().fill(settingsManager.workoutColor).frame(width: 12, height: 12)
                                Circle().fill(settingsManager.raceColor).frame(width: 12, height: 12)
                                Circle().fill(settingsManager.hikeColor).frame(width: 12, height: 12)
                            }
                        }
                    }
                    .listRowBackground(Color(white: 0.18))
                    Toggle("Large Title", isOn: $settingsManager.useLargeTitle)
                        .listRowBackground(Color(white: 0.18))
                    Toggle("Uniform Shapes", isOn: $settingsManager.useUniformShapes)
                        .listRowBackground(Color(white: 0.18))
                    Toggle("Hide Met Goal Markers", isOn: $settingsManager.hideGoalMarkersWhenMet)
                        .listRowBackground(Color(white: 0.18))
                } header: {
                    Text("Display")
                } footer: {
                    Text("When uniform shapes is on, all run types use squares instead of different shapes. When hide met goal markers is on, goal diamonds are only shown when the goal exceeds actual distance.")
                }

                Section {
                    Toggle("Include Hiking", isOn: $settingsManager.includeHiking)
                        .listRowBackground(Color(white: 0.18))
                } header: {
                    Text("Data Sources")
                } footer: {
                    Text("When on, hiking distance is added to your running totals.")
                }

                Section {
                    Button(showCopiedConfirmation ? "Copied!" : "Copy Weekly Summary") {
                        copyWeeklySummary()
                    }
                    .listRowBackground(Color(white: 0.18))
                } header: {
                    Text("Export")
                } footer: {
                    Text("Copies your running distance for the last 16 weeks to the clipboard.")
                }

                Section {
                    if backupManager.isBackupEnabled {
                        HStack {
                            Text("Folder")
                            Spacer()
                            Text(backupManager.backupFolderName ?? "Unknown")
                                .foregroundStyle(.secondary)
                        }
                        .listRowBackground(Color(white: 0.18))

                        if let lastBackup = backupManager.lastBackupDate {
                            HStack {
                                Text("Last Backup")
                                Spacer()
                                Text(lastBackupText(from: lastBackup))
                                    .foregroundStyle(.secondary)
                            }
                            .listRowBackground(Color(white: 0.18))
                        }

                        Button("Change Folder") {
                            showFolderPicker = true
                        }
                        .listRowBackground(Color(white: 0.18))

                        Button("Backup Now") {
                            backupManager.performBackup(
                                dayTypeManager: dayTypeManager,
                                weeklyGoalManager: weeklyGoalManager,
                                raceManager: raceManager,
                                settingsManager: settingsManager
                            )
                        }
                        .listRowBackground(Color(white: 0.18))

                        Button("Disable Auto-Backup", role: .destructive) {
                            backupManager.disableBackup()
                        }
                        .listRowBackground(Color(white: 0.18))
                    } else {
                        Button("Enable Auto-Backup") {
                            showFolderPicker = true
                        }
                        .listRowBackground(Color(white: 0.18))
                    }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Automatically backs up your data when you leave the app. Choose a folder in iCloud Drive or Files to keep backups safe.")
                }

                Section {
                    Button("Restore from Backup") {
                        showRestorePicker = true
                    }
                    .listRowBackground(Color(white: 0.18))
                } footer: {
                    Text("Select a kilog_backup.json file to restore your data.")
                }

                Section {
                    Button("Reset Goal Banner") {
                        hasClosedGoalBanner = false
                    }
                    .listRowBackground(Color(white: 0.18))
                } footer: {
                    Text("Show the weekly goal reminder banner again on the home screen.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(Color(white: 0.12))
            .sheet(isPresented: $showFolderPicker) {
                FolderPicker { url in
                    if let url {
                        backupManager.setBackupFolder(url: url)
                    }
                }
            }
            .sheet(isPresented: $showRestorePicker) {
                RestoreFilePicker { url in
                    if let url {
                        do {
                            try backupManager.restoreFromFile(
                                url: url,
                                dayTypeManager: dayTypeManager,
                                weeklyGoalManager: weeklyGoalManager,
                                raceManager: raceManager,
                                settingsManager: settingsManager
                            )
                            restoreError = nil
                        } catch {
                            restoreError = error.localizedDescription
                        }
                        showRestoreAlert = true
                    }
                }
            }
            .alert("Restore", isPresented: $showRestoreAlert) {
                Button("OK") {}
            } message: {
                if let error = restoreError {
                    Text("Restore failed: \(error)")
                } else {
                    Text("Data restored successfully.")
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

    private func lastBackupText(from date: Date) -> String {
        let minutes = Int(-date.timeIntervalSinceNow) / 60
        if minutes < 1 {
            return "Just now"
        } else if minutes == 1 {
            return "1 minute ago"
        } else if minutes < 60 {
            return "\(minutes) minutes ago"
        } else {
            let hours = minutes / 60
            if hours == 1 {
                return "1 hour ago"
            } else if hours < 24 {
                return "\(hours) hours ago"
            } else {
                let days = hours / 24
                return days == 1 ? "1 day ago" : "\(days) days ago"
            }
        }
    }
}

// MARK: - Color Settings View

struct ColorSettingsView: View {
    @ObservedObject var settingsManager: SettingsManager

    var body: some View {
        List {
            Section("Primary") {
                ColorPicker("Primary Color", selection: $settingsManager.primaryColor, supportsOpacity: false)
                    .listRowBackground(Color(white: 0.18))
                ColorPicker("Goal Marker", selection: $settingsManager.goalDotColor, supportsOpacity: true)
                    .listRowBackground(Color(white: 0.18))
            }

            Section("Run Types") {
                ColorPicker("Workout", selection: $settingsManager.workoutColor, supportsOpacity: false)
                    .listRowBackground(Color(white: 0.18))
                ColorPicker("Race", selection: $settingsManager.raceColor, supportsOpacity: false)
                    .listRowBackground(Color(white: 0.18))
                ColorPicker("Hike", selection: $settingsManager.hikeColor, supportsOpacity: false)
                    .listRowBackground(Color(white: 0.18))
            }

            Section {
                Button("Reset to Defaults") {
                    settingsManager.resetColors()
                }
                .listRowBackground(Color(white: 0.18))
            }
        }
        .navigationTitle("Colors")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Color(white: 0.12))
    }
}

// MARK: - Folder Picker

struct FolderPicker: UIViewControllerRepresentable {
    var onPick: (URL?) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}

// MARK: - Restore File Picker

struct RestoreFilePicker: UIViewControllerRepresentable {
    var onPick: (URL?) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json])
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}
