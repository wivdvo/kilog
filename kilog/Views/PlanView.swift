//
//  PlanView.swift
//  kilog
//

import SwiftUI

// MARK: - Plan View

/// A month of planned sessions next to what was run, and how the week adds up.
/// Runs, and gym sessions that don't count toward the week.
struct PlanView: View {
    var planManager: TrainingPlanManager
    var healthKitManager: HealthKitManager
    var goalManager: WeeklyGoalManager
    var raceManager: RaceManager
    var settingsManager: SettingsManager
    @Environment(\.scenePhase) private var scenePhase

    // Updated when the app returns, so that today moves on with the date.
    @State private var now = Date()
    // Nil for today and for the month of the selected day.
    @State private var selection: Date?
    @State private var shownMonth: Date?
    // The day whose session is being moved, until a new day is tapped.
    @State private var movingFrom: Date?
    @State private var editedDay: EditedDay?
    // Counts the taps on days and the closed editors, to scroll to the card also
    // when the same day is tapped again or its card has grown.
    @State private var cardScrolls = 0
    @State private var tallestDayCard: CGFloat = 0

    private let dayCardID = "dayCard"

    private struct EditedDay: Identifiable {
        let day: Date
        var id: Date { day }
    }

    private var calendar: Calendar { TrainingPlan.calendar }

    private func startOfMonth(_ day: Date) -> Date {
        calendar.dateInterval(of: .month, for: day)?.start ?? day
    }

    var body: some View {
        let plan = planManager.plan(healthKitManager: healthKitManager, raceManager: raceManager, now: now)
        let selected = selection ?? plan.today
        let month = startOfMonth(shownMonth ?? selected)

        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        header(month: month, plan: plan)

                        WeekPlanSummary(totals: totals(ofWeek: TrainingPlan.week(of: selected), in: plan),
                                        period: period(of: selected, today: plan.today),
                                        color: settingsManager.primaryColor)
                            .padding()
                            .glowCard()

                        PlanMonthGrid(month: month, plan: plan, selected: movingFrom == nil ? selected : nil,
                                      isMoving: movingFrom != nil, settingsManager: settingsManager,
                                      totals: { totals(ofWeek: $0, in: plan) }, onTap: { tap($0, in: plan) })
                            .padding(.vertical, 12)
                            .padding(.horizontal, 6)
                            .glowCard()

                        Group {
                            if let movingFrom {
                                moveBanner(for: planManager.sessions[movingFrom])
                                    .padding()
                                    .glowCard()
                            } else {
                                PlanDayCard(day: selected, plan: plan, planManager: planManager,
                                            onEdit: { editedDay = EditedDay(day: selected) },
                                            onMove: { movingFrom = selected })
                                    .padding()
                                    .glowCard()
                                    // Scrolled to with the card, for some space above the tab bar.
                                    .padding(.bottom, 12)
                                    .id(dayCardID)
                                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                        tallestDayCard = max(tallestDayCard, $0)
                                    }
                            }
                        }
                        // The page doesn't get shorter with a smaller card: scrolled to its end,
                        // the calendar would move under the finger.
                        .frame(minHeight: tallestDayCard, alignment: .top)
                    }
                    .padding()
                    .cardGlows()
                }
                .onChange(of: cardScrolls) {
                    // Only as far as needed, so the calendar stays put once the card is in view.
                    withAnimation { proxy.scrollTo(dayCardID) }
                }
            }
            .refreshable {
                // In a task of its own, as on the Overview.
                await Task { await healthKitManager.activate() }.value
            }
            .appBackground()
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: selected)
            .sheet(item: $editedDay, onDismiss: { cardScrolls += 1 }) { edited in
                SessionEditor(planManager: planManager, day: edited.day,
                              weekTotals: { totals(ofWeek: TrainingPlan.week(of: edited.day), in: plan, replacing: edited.day, with: $0) },
                              onMove: { movingFrom = edited.day })
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active else { return }
                // Days are kept as their start in the current time zone.
                planManager.reload()
                now = Date()
            }
        }
    }

    // MARK: Header

    private func header(month: Date, plan: TrainingPlan) -> some View {
        // Nothing older is loaded, and a year ahead is as far as goals can be planned.
        let first = startOfMonth(plan.loadedFrom ?? plan.today)
        let last = calendar.date(byAdding: .year, value: 1, to: startOfMonth(plan.today)) ?? month
        let isThisYear = calendar.isDate(month, equalTo: plan.today, toGranularity: .year)
        let format: Date.FormatStyle = isThisYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year()

        return HStack(spacing: 4) {
            Text(month.formatted(format))
                .font(.largeTitle)
                .bold()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            monthButton("Previous Month", systemImage: "chevron.left", month: month, offset: -1, plan: plan)
                .disabled(month <= first)
            monthButton("Next Month", systemImage: "chevron.right", month: month, offset: 1, plan: plan)
                .disabled(month >= last)
        }
    }

    private func monthButton(_ title: LocalizedStringKey, systemImage: String, month: Date, offset: Int,
                             plan: TrainingPlan) -> some View {
        Button(title, systemImage: systemImage) {
            guard let new = calendar.date(byAdding: .month, value: offset, to: month) else { return }
            shownMonth = new
            // While moving, the month only changes to find the new day.
            if movingFrom == nil {
                selection = new == startOfMonth(plan.today) ? nil : new
            }
        }
        .labelStyle(.iconOnly)
        .font(.title3.weight(.semibold))
        .frame(minWidth: 44, minHeight: 44)
    }

    // MARK: Moving

    private func moveBanner(for session: PlannedSession?) -> some View {
        HStack {
            Text("Tap a free day for \(session?.targetText ?? (session?.isGym == true ? session?.noteParts.title : nil) ?? "this note")")
            Spacer()
            Button("Cancel") { movingFrom = nil }
                .fontWeight(.semibold)
        }
    }

    private func tap(_ day: Date, in plan: TrainingPlan) {
        if let movingFrom {
            guard plan.canMoveSession(to: day) else { return }
            planManager.moveSession(from: movingFrom, to: day)
            self.movingFrom = nil
        }
        // Stay on this month, also for a day of the month before or after it.
        shownMonth = shownMonth ?? startOfMonth(selection ?? plan.today)
        selection = day
        cardScrolls += 1
    }

    // MARK: Weeks

    /// `session` replaces what is saved, to show what an edit does to the week.
    private func totals(ofWeek days: [Date], in plan: TrainingPlan, replacing day: Date? = nil,
                        with session: PlannedSession? = nil) -> TrainingPlan.WeekTotals {
        var plan = plan
        if let day { plan.sessions[day] = session }
        return plan.totals(ofWeek: days, goal: days.first.flatMap { goalManager.effectiveGoal(for: $0) })
    }

    private func period(of day: Date, today: Date) -> WeekPlanSummary.Period {
        let days = TrainingPlan.week(of: day)
        if days.contains(today) { return .current }
        return day < today ? .past : .future
    }
}

// MARK: - Week Summary

/// How far the week is, and where it ends with everything that is planned.
struct WeekPlanSummary: View {
    enum Period { case past, current, future }

    let totals: TrainingPlan.WeekTotals
    let period: Period
    let color: Color

    private func km(_ value: Double) -> String { PlannedSession.text(km: value) }

    private var goalText: String { totals.goal.map { "of \(km($0)) km" } ?? "km" }

    private var outcome: String {
        guard totals.goal != nil else { return "No goal for this week." }
        let end = if totals.missing > 0 {
            "\(km(totals.missing)) km short"
        } else if totals.missing < 0 {
            "\(km(-totals.missing)) km over"
        } else {
            "exactly on the goal"
        }
        switch period {
        case .past: return totals.reachesGoal ? "Goal reached." : "Ended \(end)."
        case .future: return "Plan ends \(end)."
        case .current:
            let left = max(0, (totals.goal ?? 0) - totals.distance)
            return (left < 0.05 ? "Goal reached. " : "\(km(left)) km to go. ") + "Plan ends \(end)."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                switch period {
                case .past:
                    figure("Distance", km(totals.distance), goalText)
                case .current:
                    figure("So far", km(totals.distance), goalText)
                    Spacer()
                    figure("With planned runs", km(totals.total), "km", alignment: .trailing, highlighted: totals.reachesGoal)
                case .future:
                    figure("Planned", km(totals.total), goalText, highlighted: totals.reachesGoal)
                }
            }
            if totals.goal != nil || totals.total > 0 { bar }
            Text(outcome)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weekPlanSummary")
    }

    private func figure(_ title: LocalizedStringKey, _ value: String, _ unit: String,
                        alignment: HorizontalAlignment = .leading, highlighted: Bool = false) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.title.bold().monospacedDigit())
                    .foregroundStyle(highlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Text(unit)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    /// Solid for what was run, striped for what is planned, and a line at the goal.
    private var bar: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / max(totals.goal ?? 0, totals.total, 1)
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    Rectangle().fill(color).frame(width: totals.distance * scale)
                    Stripes().stroke(color, lineWidth: 3)
                        .background(color.opacity(0.35))
                        .frame(width: totals.planned * scale)
                        .clipped()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 12)
                .background(.primary.opacity(0.12))
                .clipShape(.capsule)
                if let goal = totals.goal {
                    Capsule().fill(.primary)
                        .frame(width: 3, height: 20)
                        .offset(x: max(0, goal * scale - 3))
                }
            }
            .frame(height: 20)
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }
}

/// Diagonal lines across the whole shape.
private struct Stripes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in stride(from: rect.minX - rect.height, to: rect.maxX, by: 7) {
            path.move(to: CGPoint(x: x, y: rect.maxY + 2))
            path.addLine(to: CGPoint(x: x + rect.height / 2, y: rect.minY - 2))
        }
        return path
    }
}

// MARK: - Month Grid

/// The weeks of a month, one row each, with the total and goal of every week.
private struct PlanMonthGrid: View {
    let month: Date
    let plan: TrainingPlan
    let selected: Date?
    let isMoving: Bool
    var settingsManager: SettingsManager
    let totals: ([Date]) -> TrainingPlan.WeekTotals
    let onTap: (Date) -> Void

    private let daysOfWeek = ["M", "T", "W", "T", "F", "S", "S"]
    private let weekColumnWidth: CGFloat = 44

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(Array(daysOfWeek.enumerated()), id: \.offset) { _, day in
                    Text(day).frame(maxWidth: .infinity)
                }
                Text("Week").frame(width: weekColumnWidth)
            }
            // A fixed size, like the days below: the columns don't grow with the text.
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

            ForEach(TrainingPlan.weeks(ofMonth: month), id: \.first) { days in
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        Button {
                            onTap(day)
                        } label: {
                            PlanDayCell(day: day, plan: plan, isSelected: day == selected,
                                        isInMonth: TrainingPlan.calendar.isDate(day, equalTo: month, toGranularity: .month),
                                        settingsManager: settingsManager)
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                        .disabled(isMoving && !plan.canMoveSession(to: day))
                        .opacity(isMoving && !plan.canMoveSession(to: day) ? 0.3 : 1)
                    }
                    weekColumn(totals(days))
                        .frame(width: weekColumnWidth)
                }
            }
        }
    }

    @ViewBuilder
    private func weekColumn(_ totals: TrainingPlan.WeekTotals) -> some View {
        if totals.goal != nil || totals.total > 0 {
            VStack(spacing: 0) {
                Text(String(format: "%.0f", totals.total))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(totals.reachesGoal ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                if let goal = totals.goal {
                    Text(String(format: "/ %.0f", goal))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .padding(.top, 14)
            .accessibilityElement()
            .accessibilityLabel("Week: \(PlannedSession.text(km: totals.total)) km"
                                + (totals.goal.map { " of \(PlannedSession.text(km: $0)) km" } ?? ""))
        } else {
            Color.clear.frame(height: 1)
        }
    }
}

// MARK: - Day Cell

/// The shapes of the Overview's Daily Distance: filled for a run, a circle for a
/// race, gray for a day without the run, a dumbbell for the gym. A dashed outline
/// is still to come.
private struct PlanDayCell: View {
    private enum Badge { case reached, notReached, question }

    let day: Date
    let plan: TrainingPlan
    let isSelected: Bool
    let isInMonth: Bool
    var settingsManager: SettingsManager

    private let shapeSize: CGFloat = 34

    private var isToday: Bool { day == plan.today }

    var body: some View {
        let status = plan.status(of: day)
        VStack(spacing: 2) {
            Text(TrainingPlan.calendar.component(.day, from: day), format: .number.grouping(.never))
                .font(.system(size: 12, weight: isToday ? .bold : .medium))
                .foregroundStyle(isToday ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .padding(.horizontal, 4)
                .background { if isToday { Capsule().fill(settingsManager.primaryColor) } }
                .opacity(isInMonth ? 1 : 0.5)
            shape(for: status)
                .frame(width: shapeSize, height: shapeSize)
                .overlay(alignment: .topTrailing) { badge(for: status).offset(x: 5, y: -5) }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.primary.opacity(0.12))
                    .strokeBorder(.primary, lineWidth: 1.5)
            }
        }
        .contentShape(.rect)
        .accessibilityElement()
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide)) + ", " + description(of: status))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Shape

    private var distance: Double { plan.distances[day] ?? 0 }

    /// Like the Overview: whole kilometers from 10 up.
    private func text(_ km: Double) -> String {
        km >= 10 ? String(format: "%.0f", km) : PlannedSession.text(km: km)
    }

    /// The planned distance, or the pace of a session without one.
    private var plannedText: String {
        guard let session = plan.sessions[day] else { return "" }
        return session.distanceKm.map(text) ?? session.pace.map { PaceCalculator.format(Double($0)) } ?? ""
    }

    @ViewBuilder
    private func shape(for status: TrainingPlan.DayStatus) -> some View {
        switch status {
        case .race(let race):
            let color = settingsManager.color(for: .race)
            if distance > 0 {
                Circle().fill(color).overlay { label(text(distance)) }
            } else {
                outline(Circle(), color: color, isDashed: day >= plan.today).overlay {
                    if let km = race.distanceKm {
                        label(text(km))
                    } else {
                        Image(systemName: "flag.fill").font(.system(size: 12))
                    }
                }
            }
        case _ where distance > 0:
            RoundedRectangle(cornerRadius: 8).fill(settingsManager.primaryColor).overlay { label(text(distance)) }
        case .planned, .needsAnswer:
            outline(RoundedRectangle(cornerRadius: 8), color: settingsManager.primaryColor, isDashed: true)
                .overlay { plannedLabel }
        // Run on another day, so there is no distance on this one.
        case .reached, .notReached:
            outline(RoundedRectangle(cornerRadius: 8), color: settingsManager.primaryColor, isDashed: false)
                .overlay { plannedLabel }
        case .missed:
            // A little lighter than on the Overview, to stand out in the selected day.
            RoundedRectangle(cornerRadius: 8).fill(Color(.systemGray3))
                .overlay { plannedLabel.strikethrough().opacity(0.7) }
        case .note:
            Image(systemName: "text.alignleft").font(.system(size: 14)).foregroundStyle(.secondary)
        case .gym(let done):
            // No color of its own: green is for runs.
            outline(RoundedRectangle(cornerRadius: 8), color: .secondary, isDashed: !done)
                .opacity(done || day >= plan.today ? 1 : 0)
                .overlay {
                    Image(systemName: "dumbbell.fill").font(.system(size: 13))
                        .foregroundStyle(done || day >= plan.today ? .primary : .secondary)
                }
        case .free where day >= plan.today:
            Image(systemName: "plus").font(.system(size: 13)).foregroundStyle(.tertiary)
        case .free, .unknown, .unplannedRun:
            Color.clear
        }
    }

    private func outline(_ shape: some InsettableShape, color: Color, isDashed: Bool) -> some View {
        shape.strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: isDashed ? [4, 3] : []))
    }

    private func label(_ text: String) -> Text {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
    }

    /// Shrinks to fit, because a pace such as "10:30" is wider than a distance.
    private var plannedLabel: some View {
        label(plannedText)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 4)
    }

    // MARK: Badge

    @ViewBuilder
    private func badge(for status: TrainingPlan.DayStatus) -> some View {
        switch status {
        case .gym(let done) where distance > 0: GymBadge(done: done)
        case .reached, .gym(done: true): badgeImage("checkmark.circle.fill", symbol: .white, circle: settingsManager.primaryColor)
        case .needsAnswer: badgeImage("questionmark.circle.fill", symbol: .black, circle: .white)
        case .notReached: badgeImage("xmark.circle.fill", symbol: .white, circle: Color(.systemGray))
        // Walked or hiked instead: the distance counts, the session doesn't.
        case .missed where distance > 0: badgeImage("xmark.circle.fill", symbol: .white, circle: Color(.systemGray))
        default: EmptyView()
        }
    }

    private func badgeImage(_ name: String, symbol: Color, circle: Color) -> some View {
        Image(systemName: name)
            .symbolRenderingMode(.palette)
            .foregroundStyle(symbol, circle)
            .font(.system(size: 14, weight: .bold))
            // Sets it apart from a shape of the same color.
            .background { Circle().fill(.black).padding(-1.5) }
    }

    // MARK: Accessibility

    private func description(of status: TrainingPlan.DayStatus) -> String {
        let target = plan.sessions[day]?.targetText ?? ""
        let ran = "\(PlannedSession.text(km: distance)) km run"
        switch status {
        case .free, .unknown: return "nothing planned"
        case .note: return "note"
        case .gym(let done): return (done ? "gym done, " : "gym, ") + (plan.sessions[day]?.noteParts.title ?? "")
        case .planned: return "planned \(target)"
        case .missed: return "missed \(target)"
        case .reached: return "goal reached, planned \(target)"
        case .notReached: return "goal not reached, planned \(target)"
        case .needsAnswer: return "needs your answer, planned \(target)"
        case .unplannedRun: return ran
        case .race(let race): return "race, \(race.name)"
        }
    }
}

// MARK: - Day Card

/// The selected day: what is planned, what was run, and what can be done with it.
private struct PlanDayCard: View {
    let day: Date
    let plan: TrainingPlan
    var planManager: TrainingPlanManager
    let onEdit: () -> Void
    let onMove: () -> Void

    private var session: PlannedSession? { plan.sessions[day] }
    private var isAhead: Bool { day >= plan.today }

    private func dayName(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(day == plan.today ? "Today, \(dayName(day))" : dayName(day))
                .font(.footnote)
                .foregroundStyle(.secondary)

            switch plan.status(of: day) {
            case .free:
                title("Nothing planned")
                if isAhead {
                    button("Add a Session", isProminent: true, action: onEdit)
                }
            case .unknown:
                title(session?.targetText ?? "No data")
                note
            case .note:
                note
                if isAhead { editButtons }
            case .gym(let done):
                gym(done: done)
            case .planned:
                title(session?.targetText ?? "")
                note
                editButtons
            case .missed:
                title("Missed")
                detail("Planned \(session?.targetText ?? "")")
                note
                button("Move to Another Day", action: onMove)
            case .reached(let run, let otherDay):
                title("Goal reached")
                comparison(run, on: otherDay)
                note
                changeButton(to: false, for: run, on: otherDay)
            case .notReached(let run):
                title("Goal not reached")
                comparison(run, on: nil)
                note
                changeButton(to: true, for: run, on: nil)
            case .needsAnswer(let run, let otherDay):
                title(otherDay.map { "Was \($0.formatted(.dateTime.weekday(.wide)))’s run this session?" } ?? "Did you reach this goal?")
                comparison(run, on: otherDay)
                note
                HStack {
                    button(otherDay == nil ? "Not Reached" : "No") { answer(false, for: run, on: otherDay) }
                    button(otherDay == nil ? "Reached" : "Yes", isProminent: true) { answer(true, for: run, on: otherDay) }
                }
            case .unplannedRun:
                title("\(PlannedSession.text(km: plan.distances[day] ?? 0)) km")
                detail("Not planned")
                note
                if isAhead, session != nil { editButtons }
            case .race(let race):
                title(race.name)
                if let details = raceDetails(race) { detail(details) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Text

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.title3)
            .bold()
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("planDayTitle")
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var note: some View {
        if let note = session?.note, !note.isEmpty {
            Text(note).font(.subheadline)
        }
    }

    @ViewBuilder
    private func gym(done: Bool) -> some View {
        let parts = session?.noteParts
        Label(done ? "Gym, done" : "Gym", systemImage: "dumbbell.fill")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        title(parts?.title ?? "")
        if let details = parts?.details, !details.isEmpty {
            Text(details).font(.subheadline)
        }
        if let distance = plan.distances[day], distance > 0 {
            detail("Also \(PlannedSession.text(km: distance)) km")
        }
        // A workout from Health can't be unmarked here.
        if day <= plan.today, !done || planManager.markedGymDays.contains(day) {
            button(done ? "Mark as Not Done" : "Mark as Done") { planManager.markGym(!done, on: day) }
        }
        if isAhead { editButtons }
    }

    private func comparison(_ run: SessionMatch, on otherDay: Date?) -> some View {
        HStack(alignment: .top) {
            column("Planned", session?.targetText ?? "")
            column(otherDay.map { "Ran on \($0.formatted(.dateTime.weekday(.wide)))" } ?? "Ran", run.text)
        }
    }

    private func column(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(value)
                .fontWeight(.semibold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func raceDetails(_ race: Race) -> String? {
        let parts = [race.distanceLabel, race.targetSeconds.map { "target " + PaceCalculator.format(Double($0)) }]
        let text = parts.compactMap { $0 }.joined(separator: ", ")
        return text.isEmpty ? nil : text
    }

    // MARK: Buttons

    private var editButtons: some View {
        HStack {
            button("Move", action: onMove)
            button("Edit", action: onEdit)
        }
    }

    private func answer(_ reached: Bool, for run: SessionMatch, on otherDay: Date?) {
        planManager.answer(reached, for: run, on: otherDay, sessionOn: day)
    }

    private func changeButton(to reached: Bool, for run: SessionMatch, on otherDay: Date?) -> some View {
        button(otherDay != nil ? "Not This Run" : reached ? "Mark as Reached" : "Mark as Not Reached") {
            answer(reached, for: run, on: otherDay)
        }
    }

    @ViewBuilder
    private func button(_ title: LocalizedStringKey, isProminent: Bool = false, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            ZStack {
                // Keeps the height of a full line, so that two buttons side by side
                // stay equal when one title shrinks to fit.
                Text(verbatim: " ").hidden()
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        if isProminent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}
