//
//  GoalPlanView.swift
//  kilog
//

import SwiftUI

private let monthFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MMM"
    return f
}()

// MARK: - Goal Plan View

/// Plans the goals of all weeks up to the last race: one bar per week, and a
/// single row to change the selected week. It takes the same space for 12 weeks
/// as for a year.
struct GoalPlanView: View {
    var goalManager: WeeklyGoalManager
    let races: [Race]
    let weeks: [Date]
    /// This week's distance so far.
    let currentDistance: Double

    /// The selected week, or nil for this week. Kept outside the list, which
    /// drops the state of rows that are scrolled away.
    @Binding var selection: Date?
    var isEditing: FocusState<Bool>.Binding

    // What is being typed. It is saved when editing ends or another control is used.
    @State private var draft: String?
    // The weeks planned by the last fill, until something else changes.
    @State private var filledWeeks: [Date] = []

    /// Falls back to the last week when the plan got shorter than the selection.
    private var selectedIndex: Int {
        guard let selection else { return 0 }
        return weeks.lastIndex { $0 <= selection } ?? 0
    }

    private var selectedWeek: Date { weeks[selectedIndex] }

    var body: some View {
        if !weeks.isEmpty {
            VStack(spacing: 10) {
                GoalPlanChart(bars: bars, selectedIndex: selectedIndex, currentDistance: currentDistance, onSelect: select)
                editor
            }
            .sensoryFeedback(.selection, trigger: selectedIndex)
            .onDisappear {
                saveDraft()
                filledWeeks = []
            }
            .onChange(of: isEditing.wrappedValue) { _, editing in
                if !editing { saveDraft() }
            }
        }
    }

    private var bars: [GoalPlanChart.Bar] {
        weeks.map { week in
            let explicit = goalManager.getGoal(for: week)
            return GoalPlanChart.Bar(week: week, goal: explicit ?? goalManager.defaultGoal(for: week),
                                     isDefault: explicit == nil, hasRace: !raceNames(in: week).isEmpty)
        }
    }

    // MARK: Editor

    private var editor: some View {
        let goal = goalManager.getGoal(for: selectedWeek)
        let defaultGoal = goalManager.defaultGoal(for: selectedWeek)

        return VStack(spacing: 10) {
            HStack {
                weekButton("Previous week", systemImage: "chevron.left", offset: -1)
                VStack(spacing: 2) {
                    Text(label(for: selectedWeek))
                        .font(.subheadline)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("selectedWeek")
                weekButton("Next week", systemImage: "chevron.right", offset: 1)
            }

            HStack(spacing: 8) {
                TextField("Goal", text: goalText, prompt: Text(defaultGoal.map(Self.text) ?? "–"))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.title.bold().monospacedDigit())
                    .frame(width: 72)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(.secondary).frame(height: 1)
                    }
                    .focused(isEditing)
                    .accessibilityIdentifier("weekGoal")
                Text(goal != nil || draft?.isEmpty == false ? "km" : defaultGoal != nil ? "km, default" : "No goal")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if goal != nil {
                    Button("Remove this goal", systemImage: "xmark.circle.fill") {
                        finishEditing()
                        goalManager.removeGoals(for: [selectedWeek])
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 32, minHeight: 44)
                }
                Spacer(minLength: 0)
                if isEditing.wrappedValue {
                    // In the stepper's place, because the number pad has no return key. In
                    // the top bar it would push the page down when it appears.
                    Button("Done") { isEditing.wrappedValue = false }
                        .buttonStyle(.bordered)
                } else {
                    Stepper("Goal", onIncrement: { step(by: 1) }, onDecrement: { step(by: -1) })
                        .labelsHidden()
                }
            }

            fillButton
        }
        // Without a style of their own, all buttons in a list row react to every tap on it.
        .buttonStyle(.borderless)
        .padding(12)
        .insetPanel()
    }

    @ViewBuilder
    private var fillButton: some View {
        let gap = goalManager.unplannedWeeks(nextTo: selectedWeek, in: weeks)
        if !filledWeeks.isEmpty {
            Button {
                let filled = filledWeeks
                finishEditing()
                goalManager.removeGoals(for: filled)
            } label: {
                Text("Undo Fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        } else if !gap.isEmpty {
            Button {
                finishEditing()
                // Read again: saving what was typed can change what there is to fill.
                let gap = goalManager.unplannedWeeks(nextTo: selectedWeek, in: weeks)
                goalManager.fillGoals(gap, in: weeks)
                filledWeeks = Array(weeks[gap])
            } label: {
                Text(gap.count == 1 ? "Fill the Week in Between" : "Fill the \(gap.count) Weeks in Between")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    private func weekButton(_ title: LocalizedStringKey, systemImage: String, offset: Int) -> some View {
        Button(title, systemImage: systemImage) { select(selectedIndex + offset) }
            .labelStyle(.iconOnly)
            .font(.body.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44)
            .disabled(!weeks.indices.contains(selectedIndex + offset))
    }

    // MARK: Text

    private static func text(_ goal: Double) -> String { String(format: "%.0f", goal) }

    private var goalText: Binding<String> {
        Binding(
            get: { draft ?? goalManager.getGoal(for: selectedWeek).map(Self.text) ?? "" },
            set: { newValue in
                draft = String(newValue.filter(\.isNumber).prefix(4))
                filledWeeks = []
            }
        )
    }

    private func label(for week: Date) -> String {
        let end = Calendar.current.date(byAdding: .day, value: 7, to: week) ?? week
        return WeeklyMileage(weekStartDate: week, weekEndDate: end, distanceInKm: 0).weekRangeLabel
    }

    private var subtitle: String {
        let time = switch selectedIndex {
        case 0: String(format: "This week, %.1f km so far", currentDistance)
        case 1: "Next week"
        default: "In \(selectedIndex) weeks"
        }
        return ([time] + raceNames(in: selectedWeek)).joined(separator: " · ")
    }

    private func raceNames(in week: Date) -> [String] {
        guard let end = Calendar.current.date(byAdding: .day, value: 7, to: week) else { return [] }
        return races.filter { week <= $0.date && $0.date < end }.map(\.name)
    }

    // MARK: Changes

    private func select(_ index: Int) {
        guard weeks.indices.contains(index), index != selectedIndex else { return }
        finishEditing()
        selection = weeks[index]
    }

    private func step(by change: Double) {
        finishEditing()
        let goal = goalManager.effectiveGoal(for: selectedWeek) ?? 0
        goalManager.setGoal(for: selectedWeek, goal: max(1, goal + change))
    }

    /// Every other control first saves what was typed, for the week it was typed in.
    private func finishEditing() {
        saveDraft()
        isEditing.wrappedValue = false
        filledWeeks = []
    }

    private func saveDraft() {
        guard let draft else { return }
        if draft.isEmpty {
            goalManager.setGoal(for: selectedWeek, goal: nil)
        } else if let goal = Double(draft), goal > 0 {
            goalManager.setGoal(for: selectedWeek, goal: goal)
        }
        self.draft = nil
    }
}

// MARK: - Goal Plan Chart

/// Filled bars are planned weeks, hollow ones use the default goal, and a dot is
/// a week without a goal. Flags mark the weeks with a race.
private struct GoalPlanChart: View {
    struct Bar: Equatable {
        let week: Date
        let goal: Double?
        let isDefault: Bool
        let hasRace: Bool
    }

    let bars: [Bar]
    let selectedIndex: Int
    let currentDistance: Double
    let onSelect: (Int) -> Void

    @State private var width: CGFloat = 0

    private static let planned = SettingsManager.defaultPrimaryColor
    private static let selected = Color(hex: 0x8CC653)
    private static let done = Color(hex: 0xA9DD74)
    private static let axisWidth: CGFloat = 32
    private static let top: CGFloat = 24

    var body: some View {
        Canvas { context, size in draw(in: context, size: size) }
            .frame(height: 150)
            .contentShape(.rect)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onTapGesture { location in select(at: location.x) }
            .gesture(HorizontalPan { select(at: $0) })
            .accessibilityElement()
            .accessibilityLabel("Weekly goals")
            .accessibilityValue(accessibilityValue)
            .accessibilityIdentifier("goalPlan")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onSelect(selectedIndex + 1)
                case .decrement: onSelect(selectedIndex - 1)
                @unknown default: break
                }
            }
    }

    private var accessibilityValue: String {
        let bar = bars[selectedIndex]
        let week = bar.week.formatted(date: .long, time: .omitted)
        let goal = bar.goal.map { String(format: "%.0f km", $0) + (bar.isDefault ? ", default" : "") } ?? "no goal"
        return "Week of \(week), \(goal)" + (bar.hasRace ? ", race" : "")
    }

    private func select(at x: CGFloat) {
        guard width > Self.axisWidth else { return }
        let position = (x - Self.axisWidth) / (width - Self.axisWidth) * CGFloat(bars.count)
        onSelect(min(max(Int(position), 0), bars.count - 1))
    }

    // MARK: Drawing

    private func draw(in context: GraphicsContext, size: CGSize) {
        let bottom = size.height - 24
        let highest = max(20, currentDistance, bars.compactMap(\.goal).max() ?? 0)
        let step = [10, 20, 50, 100, 200, 500].first { highest / $0 <= 4 } ?? 1000
        let scale = max(highest * 1.04, step)
        func y(_ km: Double) -> CGFloat { bottom - (bottom - Self.top) * km / scale }

        for km in stride(from: 0, through: scale, by: step) {
            let line = Path { path in
                path.move(to: CGPoint(x: Self.axisWidth, y: y(km)))
                path.addLine(to: CGPoint(x: size.width, y: y(km)))
            }
            context.stroke(line, with: .color(.primary.opacity(0.15)), lineWidth: 1)
            context.draw(Text(String(format: "%.0f", km)).font(.caption2).foregroundStyle(.secondary),
                         at: CGPoint(x: Self.axisWidth - 6, y: y(km)), anchor: .trailing)
        }

        let slot = (size.width - Self.axisWidth) / CGFloat(bars.count)
        let barWidth = max(3, slot * 0.7)
        let radius = min(4, barWidth / 3)
        let labels = monthLabels(slot: slot, width: size.width)

        for (index, bar) in bars.enumerated() {
            let isSelected = index == selectedIndex
            let left = Self.axisWidth + slot * CGFloat(index)
            let middle = left + slot / 2
            func column(_ km: Double) -> CGRect {
                CGRect(x: middle - barWidth / 2, y: y(km), width: barWidth, height: bottom - y(km))
            }

            if isSelected {
                let highlight = CGRect(x: left, y: Self.top - 4, width: slot, height: bottom - Self.top + 4)
                context.fill(Path(roundedRect: highlight, cornerRadius: min(5, slot / 3)), with: .color(.primary.opacity(0.13)))
            }

            if let goal = bar.goal, !bar.isDefault {
                // This week's goal stays in the background of the distance so far.
                let color = (isSelected ? Self.selected : Self.planned).opacity(index == 0 ? 0.55 : 1)
                context.fill(Path(roundedRect: column(goal), cornerRadius: radius), with: .color(color))
            } else if let goal = bar.goal {
                let outline = Path(roundedRect: column(goal).insetBy(dx: 0.65, dy: 0.65), cornerRadius: radius)
                context.stroke(outline, with: .color(.primary.opacity(isSelected ? 0.9 : 0.5)), lineWidth: 1.3)
            } else {
                let dot = min(2.5, barWidth / 2.4)
                let circle = CGRect(x: middle - dot, y: bottom - 4 - dot, width: dot * 2, height: dot * 2)
                context.fill(Path(ellipseIn: circle), with: .color(.primary.opacity(isSelected ? 0.9 : 0.5)))
            }
            if index == 0, currentDistance > 0 {
                context.fill(Path(roundedRect: column(currentDistance), cornerRadius: radius), with: .color(Self.done))
            }

            if bar.hasRace {
                // The last flag points left, so that it isn't cut off.
                drawFlag(in: context, at: middle, pointing: middle > size.width - 14 ? -1 : 1)
            }

            if let label = labels[index] {
                context.draw(Text(label).font(.caption2).foregroundStyle(.secondary),
                             at: CGPoint(x: left, y: size.height), anchor: .bottomLeading)
            }
        }
    }

    /// The month under the first week that reaches into it, where there is room. The
    /// first week shows its own month, unless the next one starts right after it.
    private func monthLabels(slot: CGFloat, width: CGFloat) -> [Int: String] {
        let calendar = Calendar.current
        let ends = bars.map { calendar.date(byAdding: .day, value: 6, to: $0.week) ?? $0.week }
        let starts = ends.indices.filter { $0 > 0 && calendar.component(.day, from: ends[$0]) <= 7 }
        let spacing = Int((32 / slot).rounded(.up))
        var labels: [Int: String] = [:]
        var next = 0
        if let first = bars.first, (starts.first ?? .max) >= spacing {
            labels[0] = monthFormatter.string(from: first.week)
            next = spacing
        }
        for index in starts where index >= next && Self.axisWidth + slot * CGFloat(index) < width - 24 {
            labels[index] = monthFormatter.string(from: ends[index])
            next = index + spacing
        }
        return labels
    }

    private func drawFlag(in context: GraphicsContext, at x: CGFloat, pointing direction: CGFloat) {
        let cloth = Path { path in
            path.move(to: CGPoint(x: x, y: 3))
            path.addLine(to: CGPoint(x: x + 10 * direction, y: 3))
            path.addLine(to: CGPoint(x: x + 7 * direction, y: 7))
            path.addLine(to: CGPoint(x: x + 10 * direction, y: 11))
            path.addLine(to: CGPoint(x: x, y: 11))
            path.closeSubpath()
        }
        let pole = Path { path in
            path.move(to: CGPoint(x: x, y: 3))
            path.addLine(to: CGPoint(x: x, y: 18))
        }
        context.fill(cloth, with: .color(.primary))
        context.stroke(pole, with: .color(.primary), lineWidth: 1.6)
    }
}

// MARK: - Horizontal Pan

/// A pan that only starts sideways. A SwiftUI drag would also catch vertical
/// movement, and the list couldn't be scrolled from the chart.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let onChange: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        if recognizer.state == .began || recognizer.state == .changed {
            onChange(context.converter.localLocation.x)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
