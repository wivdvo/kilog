//
//  RaceView.swift
//  kilog
//

import SwiftUI

// MARK: - Race View

struct RaceView: View {
    var raceManager: RaceManager
    var healthKitManager: HealthKitManager
    var historyStore: HistoryStore
    var settingsManager: SettingsManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingAddRace = false
    @State private var showingPaceCalculator = false
    @State private var selectedRace: Race?

    // The two sources never overlap: older ones end where the Overview begins.
    private var workouts: [WorkoutSummary] {
        (historyStore.olderWorkouts[.run] ?? []) + (healthKitManager.recentWorkouts[.run] ?? [])
    }

    /// Set only while the tab needs workouts from before the Overview's weeks.
    private var olderWorkoutsRequest: HistoryConfiguration? {
        guard scenePhase == .active,
              let configuration = HistoryConfiguration(healthKitManager: healthKitManager, settingsManager: settingsManager),
              raceManager.pastRaces.contains(where: { $0.date < configuration.end }) else { return nil }
        return configuration
    }

    private func result(for race: Race, in workouts: [WorkoutSummary]) -> RaceResult? {
        race.result(choice: raceManager.resultChoices[race.id], runs: race.runs(in: workouts))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {} header: {
                    VStack(alignment: .leading, spacing: 16) {
                        PageTitle("Races")
                        HStack(spacing: 12) {
                            // Not a NavigationLink: in a list that takes over the whole row.
                            Button("Pace Calculator", systemImage: "stopwatch") { showingPaceCalculator = true }
                            Button("Add Race", systemImage: "plus") { showingAddRace = true }
                                .disabled(raceManager.races.count >= RaceManager.maxRaces)
                        }
                        .buttonStyle(PillButtonStyle())
                    }
                    .pageHeader()
                }

                let workouts = workouts
                let upcoming = raceManager.upcomingRaces

                if !upcoming.isEmpty {
                    Section("Upcoming") {
                        ForEach(upcoming) { race in
                            row(for: race, countdown: raceManager.countdownText(for: race),
                                // A race can already be run on race day itself.
                                result: raceManager.daysUntil(race) == 0 ? result(for: race, in: workouts) : nil)
                        }
                    }
                }

                ForEach(RaceManager.byYear(raceManager.pastRaces), id: \.year) { year, races in
                    Section(String(year)) {
                        ForEach(races) { race in
                            row(for: race, countdown: nil, result: result(for: race, in: workouts))
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 16, for: .scrollContent)
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .appBackground()
            .navigationDestination(isPresented: $showingPaceCalculator) { PaceCalculatorView() }
            .sheet(isPresented: $showingAddRace) {
                RaceEditor(raceManager: raceManager, race: nil)
            }
            .sheet(item: $selectedRace) { race in
                if raceManager.isPast(race) || result(for: race, in: workouts) != nil {
                    RaceResultView(raceManager: raceManager, original: race, workouts: workouts,
                                   isLoading: historyStore.isLoading)
                } else {
                    RaceEditor(raceManager: raceManager, race: race)
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    raceManager.refresh()
                }
            }
            .task(id: olderWorkoutsRequest) {
                if let olderWorkoutsRequest { await historyStore.load(olderWorkoutsRequest) }
            }
        }
    }

    private func row(for race: Race, countdown: String?, result: RaceResult?) -> some View {
        Button {
            selectedRace = race
        } label: {
            RaceRow(race: race, countdown: countdown, result: result)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                withAnimation {
                    raceManager.removeRace(race)
                }
            } label: {
                Label("Delete", systemImage: "trash")
            }
            // The app tint would otherwise override the destructive red.
            .tint(.red)
        }
    }
}

// MARK: - Race Row

private struct RaceRow: View {
    let race: Race
    // Only for upcoming races.
    let countdown: String?
    let result: RaceResult?

    private var details: String {
        // Past races are listed under their year.
        let date = countdown == nil
            ? race.date.formatted(.dateTime.day().month(.abbreviated))
            : race.date.formatted(date: .abbreviated, time: .omitted)
        if let distance = race.distanceLabel { return "\(date) · \(distance)" }
        if let runKm = result?.runKm { return "\(date) · " + String(format: "%.2f km run", runKm) }
        return date
    }

    private var plan: String? {
        guard let target = race.targetSeconds else { return nil }
        let time = PaceCalculator.format(Double(target))
        return race.targetPace.map { "\(time) · \(PaceCalculator.format($0)) /km" } ?? time
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(race.name)
                    .font(.body)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                if let countdown {
                    Text(countdown)
                        .font(.subheadline)
                        .foregroundStyle(.tint)
                }
                if let result {
                    Text(PaceCalculator.format(Double(result.seconds)))
                        .font(.body.monospacedDigit())
                        .fontWeight(.semibold)
                    ResultNote(race: race, result: result)
                        .font(.caption.monospacedDigit())
                } else if let plan {
                    Text(countdown == nil ? "Target \(plan)" : plan)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.trailing)
        }
        // Makes the space between the texts tappable too.
        .contentShape(.rect)
    }
}

/// "0:48 under target", in the accent color when the target was met. For a run of
/// another length than the race, its distance.
struct ResultNote: View {
    let race: Race
    let result: RaceResult

    var body: some View {
        if !result.coversRace, let runKm = result.runKm {
            Text(String(format: "%.2f km run", runKm))
                .foregroundStyle(.secondary)
        } else if let target = race.targetSeconds {
            let comparison = TargetComparison(seconds: result.seconds, target: target)
            Text(comparison.text)
                .foregroundStyle(comparison.isMet ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
    }
}

// MARK: - Pace Calculator View

struct PinnedPaceResult: Identifiable, Codable, Equatable {
    let id: UUID
    let distanceLabel: String
    let inputLabel: String
    let resultLabel: String
    let isReversed: Bool

    init(distanceLabel: String, inputLabel: String, resultLabel: String, isReversed: Bool) {
        self.id = UUID()
        self.distanceLabel = distanceLabel
        self.inputLabel = inputLabel
        self.resultLabel = resultLabel
        self.isReversed = isReversed
    }
}

struct PaceCalculatorView: View {
    enum RaceDistance: Hashable, RawRepresentable {
        case fiveK
        case tenK
        case halfMarathon
        case marathon
        case custom(Double)

        init?(rawValue: String) {
            switch rawValue {
            case "5k": self = .fiveK
            case "10k": self = .tenK
            case "half": self = .halfMarathon
            case "marathon": self = .marathon
            default:
                if rawValue.hasPrefix("custom:"),
                   let km = Double(rawValue.dropFirst(7)) {
                    self = .custom(km)
                } else {
                    return nil
                }
            }
        }

        var rawValue: String {
            switch self {
            case .fiveK: return "5k"
            case .tenK: return "10k"
            case .halfMarathon: return "half"
            case .marathon: return "marathon"
            case .custom(let km): return "custom:\(km)"
            }
        }

        var distanceKm: Double {
            switch self {
            case .fiveK: return 5.0
            case .tenK: return 10.0
            case .halfMarathon: return 21.0975
            case .marathon: return 42.195
            case .custom(let km): return km
            }
        }

        var label: String {
            switch self {
            case .fiveK: return "5 km"
            case .tenK: return "10 km"
            case .halfMarathon: return "Half Marathon"
            case .marathon: return "Marathon"
            case .custom(let km):
                let formatted = km.truncatingRemainder(dividingBy: 1) == 0
                    ? String(format: "%.0f", km)
                    : String(format: "%.2f", km)
                return "\(formatted) km"
            }
        }

        static let standard: [RaceDistance] = [.fiveK, .tenK, .halfMarathon, .marathon]

        /// The standard distance of this length, or else a custom one.
        init(km: Double) {
            self = Self.standard.first { $0.matches(km) } ?? .custom(km)
        }

        /// Whether `km` would be listed as this same distance.
        func matches(_ km: Double) -> Bool {
            distanceKm == km || label == RaceDistance.custom(km).label
        }
    }

    @AppStorage("paceCalculatorDistance") private var selectedDistance: RaceDistance = .fiveK
    @State private var customDistances = Self.savedCustomDistances
    @State private var showingCustomInput = false
    @State private var customDistanceText = ""

    // Input fields
    @State private var hours = ""
    @State private var minutes = ""
    @State private var seconds = ""
    private enum InputField { case hours, minutes, seconds }
    @FocusState private var focusedField: InputField?
    // false = pace -> time, true = time -> pace
    @State private var isReversed = false

    @State private var pinnedResults: [PinnedPaceResult] = {
        guard let data = UserDefaults.standard.data(forKey: "pinnedPaceResults"),
              let decoded = try? JSONDecoder().decode([PinnedPaceResult].self, from: data) else {
            return []
        }
        return decoded
    }()

    private func savePinnedResults(_ results: [PinnedPaceResult]) {
        pinnedResults = results
        UserDefaults.standard.set(try? JSONEncoder().encode(results), forKey: "pinnedPaceResults")
    }

    private var allDistances: [RaceDistance] {
        var distances = RaceDistance.standard
        // Older versions could store the same distance twice.
        for d in customDistances where !distances.contains(.custom(d)) {
            distances.append(.custom(d))
        }
        if case .custom(let km) = selectedDistance, !customDistances.contains(km) {
            distances.append(.custom(km))
        }
        return distances
    }

    static var savedCustomDistances: [Double] {
        (UserDefaults.standard.array(forKey: "paceCalculatorCustomDistances") as? [Double]) ?? []
    }

    private func saveCustomDistances(_ distances: [Double]) {
        customDistances = distances
        UserDefaults.standard.set(distances, forKey: "paceCalculatorCustomDistances")
    }

    /// Selects the distance, adding it first unless it's already listed.
    private func addCustomDistance(_ km: Double) {
        if let listed = allDistances.first(where: { $0.matches(km) }) {
            selectedDistance = listed
        } else {
            saveCustomDistances(customDistances + [km])
            selectedDistance = .custom(km)
        }
    }

    private func deleteCustomDistance(_ km: Double) {
        saveCustomDistances(customDistances.filter { $0 != km })
        selectedDistance = .fiveK
    }

    private var placeholderText: String {
        isReversed ? "--:-- /km" : "--:--:--"
    }

    // The typed time or pace. Hours only exist when entering a time.
    private var inputSeconds: Double {
        PaceCalculator.seconds(hours: isReversed ? hours : "", minutes: minutes, seconds: seconds)
    }

    private var inputDescription: String {
        if isReversed {
            return PaceCalculator.format(inputSeconds)
        } else {
            return PaceCalculator.format(inputSeconds) + " /km"
        }
    }

    private var canPin: Bool {
        resultText != placeholderText
    }

    private func pinCurrentResult() {
        guard canPin else { return }
        let pinned = PinnedPaceResult(
            distanceLabel: selectedDistance.label,
            inputLabel: inputDescription,
            resultLabel: resultText,
            isReversed: isReversed
        )
        var results = pinnedResults
        results.insert(pinned, at: 0)
        savePinnedResults(results)
    }

    // Keeps up to three digits. Values above 59 are kept as typed and carry
    // over, so 90 minutes counts as 1:30:00.
    private func limitToDigits(_ value: inout String) {
        value = String(value.prefix(3)).filter { $0.isNumber }
    }

    private var resultText: String {
        guard inputSeconds > 0 else { return placeholderText }
        let distance = selectedDistance.distanceKm
        return isReversed
            ? PaceCalculator.format(inputSeconds / distance) + " /km"
            : PaceCalculator.format(inputSeconds * distance)
    }

    var body: some View {
        Form {
            Section {
                Picker("Distance", selection: $selectedDistance) {
                    ForEach(allDistances, id: \.self) { distance in
                        Text(distance.label).tag(distance)
                    }
                }

                Button("Add Custom Distance...") {
                    customDistanceText = ""
                    showingCustomInput = true
                }

                if case .custom(let km) = selectedDistance {
                    Button("Delete \(selectedDistance.label)", role: .destructive) {
                        withAnimation { deleteCustomDistance(km) }
                    }
                    // The app tint would otherwise override the destructive red.
                    .tint(.red)
                }
            }

            Section {
                // Three time fields only just fit next to the result, so the colons
                // keep their size and the result shrinks when space runs out.
                HStack(spacing: 16) {
                    // Input side
                    VStack(spacing: 8) {
                        Text(isReversed ? "Time" : "Pace")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            if isReversed {
                                TextField("h", text: $hours)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 36)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 8)
                                    .insetPanel()
                                    .focused($focusedField, equals: .hours)
                                    .onChange(of: hours) { _, _ in limitToDigits(&hours) }
                                Text(":")
                                    .fixedSize()
                                    .foregroundStyle(.secondary)
                            }
                            TextField("min", text: $minutes)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.center)
                                .frame(width: 36)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 8)
                                .insetPanel()
                                .focused($focusedField, equals: .minutes)
                                .onChange(of: minutes) { _, _ in limitToDigits(&minutes) }
                            Text(":")
                                .fixedSize()
                                .foregroundStyle(.secondary)
                            TextField("sec", text: $seconds)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.center)
                                .frame(width: 36)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 8)
                                .insetPanel()
                                .focused($focusedField, equals: .seconds)
                                .onChange(of: seconds) { _, _ in limitToDigits(&seconds) }
                        }
                        if !isReversed {
                            Text("/km")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Swap button
                    Button {
                        withAnimation {
                            isReversed.toggle()
                            hours = ""
                            minutes = ""
                            seconds = ""
                        }
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.title3)
                            .foregroundStyle(.tint)
                    }
                    .buttonStyle(.plain)

                    // Result side
                    VStack(spacing: 8) {
                        Text(isReversed ? "Pace" : "Time")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(resultText)
                            .font(.title2.monospacedDigit())
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                }

                Button {
                    pinCurrentResult()
                } label: {
                    Label("Pin Result", systemImage: "pin")
                }
                .disabled(!canPin)
            }

            if !pinnedResults.isEmpty {
                PinnedResultsSection(pinnedResults: $pinnedResults, onSave: savePinnedResults)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        // The number pad has no return key.
        .toolbar {
            if focusedField != nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { focusedField = nil }
                }
            }
        }
        .navigationTitle("Pace Calculator")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .appBackground()
        .alert("Custom Distance", isPresented: $showingCustomInput) {
            TextField("Distance in km", text: $customDistanceText)
                .keyboardType(.decimalPad)
            Button("Add") {
                if let km = PaceCalculator.distance(from: customDistanceText) {
                    addCustomDistance(km)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter distance in kilometers")
        }
    }
}

private struct PinnedResultsSection: View {
    @Binding var pinnedResults: [PinnedPaceResult]
    var onSave: ([PinnedPaceResult]) -> Void

    var body: some View {
        Section("Pinned") {
            ForEach(pinnedResults) { pinned in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pinned.resultLabel)
                            .font(.body.monospacedDigit())
                            .fontWeight(.medium)
                        Text("\(pinned.distanceLabel) @ \(pinned.inputLabel)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: pinned.isReversed ? "figure.run" : "stopwatch")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        withAnimation {
                            var results = pinnedResults
                            if let index = results.firstIndex(where: { $0.id == pinned.id }) {
                                results.remove(at: index)
                                onSave(results)
                            }
                        }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    // The app tint would otherwise override the destructive red.
                    .tint(.red)
                }
            }
        }
    }
}
