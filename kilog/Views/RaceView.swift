//
//  RaceView.swift
//  kilog
//

import SwiftUI

// MARK: - Race View

struct RaceView: View {
    var raceManager: RaceManager
    @Environment(\.scenePhase) private var scenePhase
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
            Form {
                Section {
                    NavigationLink {
                        PaceCalculatorView()
                    } label: {
                        Label("Pace Calculator", systemImage: "stopwatch")
                    }
                    .listRowBackground(Color.cardFill)
                }

                // A custom row background would give swiped rows a square edge, so
                // the race rows keep the system one.
                let upcoming = raceManager.upcomingRaces
                let past = raceManager.pastRaces.reversed()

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
                                    .foregroundStyle(.tint)
                            }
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
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Races")
            .navigationBarTitleDisplayMode(.inline)
            .appBackground()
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
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    raceManager.refresh()
                }
            }
        }
    }
}

// MARK: - Add Race View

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
    }

    @AppStorage("paceCalculatorDistance") private var selectedDistance: RaceDistance = .fiveK
    @State private var customDistances: [Double] = {
        (UserDefaults.standard.array(forKey: "paceCalculatorCustomDistances") as? [Double]) ?? []
    }()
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
        var distances: [RaceDistance] = [.fiveK, .tenK, .halfMarathon, .marathon]
        for d in customDistances {
            distances.append(.custom(d))
        }
        if case .custom(let km) = selectedDistance, !customDistances.contains(km) {
            distances.append(.custom(km))
        }
        return distances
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
                .listRowBackground(Color.cardFill)

                Button("Add Custom Distance...") {
                    customDistanceText = ""
                    showingCustomInput = true
                }
                .listRowBackground(Color.cardFill)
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
                .listRowBackground(Color.cardFill)

                Button {
                    pinCurrentResult()
                } label: {
                    Label("Pin Result", systemImage: "pin")
                }
                .disabled(!canPin)
                .listRowBackground(Color.cardFill)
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
                    customDistances.append(km)
                    UserDefaults.standard.set(customDistances, forKey: "paceCalculatorCustomDistances")
                    selectedDistance = .custom(km)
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
                .listRowBackground(Color.cardFill)
            }
        }
    }
}

// MARK: - Add Race View

struct AddRaceView: View {
    var raceManager: RaceManager
    @Binding var isPresented: Bool
    @State private var raceName = ""
    @State private var raceDate = Date()
    
    var body: some View {
        NavigationStack {
            Form {
                TextField("Race Name", text: $raceName)
                    .listRowBackground(Color.cardFill)
                
                DatePicker("Date", selection: $raceDate, in: Date()..., displayedComponents: .date)
                    .listRowBackground(Color.cardFill)
            }
            .navigationTitle("Add Race")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .appBackground()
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
