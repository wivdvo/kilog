//
//  HistoryView.swift
//  kilog
//

import SwiftUI
import Charts

// MARK: - History Card

/// One chart on the History tab. Cards are user-arranged and persisted as JSON.
struct HistoryCard: Identifiable, Codable, Equatable {
    var id = UUID()
    var metric: HistoryMetric

    static let defaults = [HistoryCard(metric: .distance), HistoryCard(metric: .pace)]
}

// Cached formatters for bucket labels.
private let shortDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "d MMM yyyy"
    return f
}()

private let monthLabelFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MMMM yyyy"
    return f
}()

// MARK: - History View

/// Long-range charts over all Health data. Every card shares the same window,
/// interval and scroll position, so metrics line up for the same period.
/// Older workouts are only loaded once this tab is opened; the Overview's
/// recent weeks are reused rather than fetched again.
struct HistoryView: View {
    var healthKitManager: HealthKitManager
    var historyStore: HistoryStore
    var settingsManager: SettingsManager
    @AppStorage("selectedActivity") private var selectedActivity: ActivityMode = .run
    @AppStorage("history.window") private var window: HistoryWindow = .months6
    // A hand-picked interval lasts until the window changes; otherwise each
    // window uses its own default.
    @State private var intervalOverride: HistoryInterval?
    @AppStorage("history.cards") private var cardsData = Data()
    @Environment(\.scenePhase) private var scenePhase
    // Leading edge of the visible range, shared by every card.
    @State private var scrollX = Date()
    @State private var hasPositioned = false
    @State private var selection: Date?
    @State private var pointsByMetric: [HistoryMetric: [HistoryPoint]] = [:]
    @State private var now = Date()
    @State private var isEditing = false
    // Pulling to refresh has its own spinner.
    @State private var isPullRefreshing = false

    // MARK: Derived State

    private var showActivityPicker: Bool {
        settingsManager.includeRunning && settingsManager.includeCycling
    }

    private var activity: ActivityMode {
        if settingsManager.includeRunning && settingsManager.includeCycling {
            return selectedActivity
        }
        return settingsManager.includeCycling && !settingsManager.includeRunning ? .bike : .run
    }

    private var cards: [HistoryCard] {
        get { (try? JSONDecoder().decode([HistoryCard].self, from: cardsData)) ?? HistoryCard.defaults }
        nonmutating set { cardsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    private var configuration: HistoryConfiguration? {
        guard healthKitManager.isAuthorized, let end = healthKitManager.windowStart else { return nil }
        return HistoryConfiguration(
            includeRunning: settingsManager.includeRunning,
            includeCycling: settingsManager.includeCycling,
            includeHiking: settingsManager.includeHiking,
            includeWalking: settingsManager.includeWalking,
            end: end
        )
    }

    // The two sources never overlap: older ones end where the Overview begins.
    private var workouts: [WorkoutSummary] {
        (historyStore.olderWorkouts[activity] ?? []) + (healthKitManager.recentWorkouts[activity] ?? [])
    }

    // Nil until the older workouts are in, because the recent weeks alone would
    // show a total that is too low.
    private var yearTotals: YearTotals? {
        guard historyStore.olderWorkouts[activity] != nil, historyStore.error == nil else { return nil }
        return YearTotals(workouts: workouts, activity: activity, now: Date(), calendar: calendar)
    }

    private var interval: HistoryInterval {
        intervalOverride ?? window.defaultInterval
    }

    private var showsHeartRate: Bool {
        cards.contains { $0.metric == .heartRate }
    }

    // Starts at the first month with data (the coarsest bucket), so switching
    // intervals never moves the chart's left edge.
    private var domainStart: Date {
        let earliest = workouts.map(\.start).min()
            ?? healthKitManager.windowStart
            ?? now.addingTimeInterval(-16 * 7 * 86_400)
        return calendar.dateInterval(of: .month, for: earliest)?.start ?? earliest
    }

    private var domainLength: TimeInterval {
        max(now.timeIntervalSince(domainStart), 86_400)
    }

    private var visibleLength: TimeInterval {
        window.length(domain: domainLength)
    }

    private func isPinnedToToday(leading: Date, length: TimeInterval) -> Bool {
        leading.addingTimeInterval(length) >= now.addingTimeInterval(-43_200)
    }

    private func pinToToday() {
        scrollX = now.addingTimeInterval(-visibleLength)
    }

    // Everything the charted points depend on; scrolling isn't part of it.
    private struct PointsKey: Equatable {
        let workouts: [WorkoutSummary]
        let heartRates: [UUID: Double]
        let metrics: [HistoryMetric]
        let activity: ActivityMode
        let interval: HistoryInterval
    }

    private var pointsKey: PointsKey {
        PointsKey(workouts: workouts, heartRates: showsHeartRate ? historyStore.heartRates : [:],
                  metrics: cards.map(\.metric), activity: activity, interval: interval)
    }

    private func recomputePoints() {
        now = Date()
        var result: [HistoryMetric: [HistoryPoint]] = [:]
        for metric in Set(cards.map(\.metric)) {
            result[metric] = HistorySeries.points(
                workouts: workouts, heartRates: historyStore.heartRates, metric: metric,
                activity: activity, interval: interval,
                from: domainStart, to: now, calendar: calendar
            )
        }
        pointsByMetric = result
    }

    /// Reads the recent weeks and the older workouts again.
    private func refresh() async {
        isPullRefreshing = true
        defer { isPullRefreshing = false }
        await healthKitManager.activate()
        if let configuration { await historyStore.reload(configuration) }
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            Group {
                if healthKitManager.isAuthorized {
                    content
                } else {
                    ContentUnavailableView(
                        "Health Access Needed",
                        systemImage: "heart.text.square",
                        description: Text("Grant access to your Health data on the Overview tab.")
                    )
                }
            }
            .appBackground()
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if !isPinnedToToday(leading: scrollX, length: visibleLength) {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Today") {
                            withAnimation { pinToToday() }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { isEditing = true }
                }
            }
            .sheet(isPresented: $isEditing) {
                HistoryCardEditor(
                    cards: Binding(get: { cards }, set: { cards = $0 }),
                    activity: activity
                )
            }
        }
        // Opening the tab is what starts loading older workouts. Going to the
        // background cancels loading, so returning to the app resumes it.
        .task(id: scenePhase == .active ? configuration : nil) {
            guard scenePhase == .active, let configuration else { return }
            await historyStore.load(configuration)
        }
        .task(id: showsHeartRate) {
            if showsHeartRate { await historyStore.checkHeartRateAccess() }
        }
        .task(id: HeartRateRequest(ids: showsHeartRate ? workouts.map(\.id) : [],
                                   access: historyStore.heartRateAccess,
                                   isActive: scenePhase == .active)) {
            guard showsHeartRate, scenePhase == .active else { return }
            await historyStore.loadHeartRates(for: workouts)
        }
        .onChange(of: pointsKey, initial: true) { recomputePoints() }
        .onChange(of: domainStart) { oldStart, _ in
            // Keep today on the right edge while older data arrives, unless
            // the user has scrolled back.
            let oldLength = window.length(domain: max(now.timeIntervalSince(oldStart), 86_400))
            if isPinnedToToday(leading: scrollX, length: oldLength) { pinToToday() }
        }
        .onChange(of: window) { oldWindow, _ in
            intervalOverride = nil
            // Keep the right edge where it was.
            let trailing = min(scrollX.addingTimeInterval(oldWindow.length(domain: domainLength)), now)
            scrollX = max(domainStart, trailing.addingTimeInterval(-visibleLength))
        }
        .onAppear {
            let wasPinned = isPinnedToToday(leading: scrollX, length: visibleLength)
            now = Date()
            if !hasPositioned || wasPinned { pinToToday() }
            hasPositioned = true
        }
    }

    private struct HeartRateRequest: Equatable {
        let ids: [UUID]
        let access: HistoryStore.HeartRateAccess
        let isActive: Bool
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    Text("History")
                        .font(.largeTitle)
                        .bold()
                    Spacer()
                    if showActivityPicker {
                        Picker("Activity", selection: $selectedActivity) {
                            ForEach(ActivityMode.allCases, id: \.self) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                }

                YearTotalsCard(totals: yearTotals, activity: activity, now: Date(), calendar: calendar)

                controls

                if historyStore.isLoading && !isPullRefreshing {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Loading older workouts…")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                } else if historyStore.error != nil {
                    HStack {
                        Text("Couldn’t load older workouts.")
                        Button("Retry") {
                            Task {
                                if let configuration { await historyStore.load(configuration) }
                            }
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                ForEach(cards) { card in
                    HistoryMetricCard(
                        metric: card.metric,
                        activity: activity,
                        points: pointsByMetric[card.metric] ?? [],
                        summary: HistorySeries.summary(
                            workouts: workouts, heartRates: historyStore.heartRates,
                            metric: card.metric, activity: activity,
                            from: scrollX, to: scrollX.addingTimeInterval(visibleLength)
                        ),
                        window: window,
                        interval: interval,
                        domain: domainStart...now,
                        visibleLength: visibleLength,
                        visibleRange: scrollX...scrollX.addingTimeInterval(visibleLength),
                        color: settingsManager.primaryColor,
                        needsHeartRateAccess: card.metric == .heartRate && historyStore.heartRateAccess == .needsRequest,
                        heartRateAccessFailed: historyStore.heartRateAccessError != nil,
                        requestHeartRateAccess: { Task { await historyStore.requestHeartRateAccess() } },
                        scrollX: $scrollX,
                        selection: $selection
                    )
                }
            }
            .padding()
            .cardGlows()
        }
        .refreshable {
            // SwiftUI can cancel this action when the view updates mid-refresh,
            // so the work runs in a task of its own.
            await Task { await refresh() }.value
        }
        .onChange(of: selection.map { interval.bucketStart(for: $0, calendar: calendar) }) { old, new in
            if old != nil && new != nil && old != new {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Window", selection: $window) {
                ForEach(HistoryWindow.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            Picker("Interval", selection: Binding(get: { interval }, set: { intervalOverride = $0 })) {
                ForEach(HistoryInterval.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

// MARK: - Metric Card

private struct HistoryMetricCard: View {
    let metric: HistoryMetric
    let activity: ActivityMode
    let points: [HistoryPoint]
    let summary: Double?
    let window: HistoryWindow
    let interval: HistoryInterval
    let domain: ClosedRange<Date>
    let visibleLength: TimeInterval
    let visibleRange: ClosedRange<Date>
    let color: Color
    let needsHeartRateAccess: Bool
    let heartRateAccessFailed: Bool
    let requestHeartRateAccess: () -> Void
    @Binding var scrollX: Date
    @Binding var selection: Date?

    private var selectedPoint: HistoryPoint? {
        guard let selection else { return nil }
        return points.min {
            abs($0.x.timeIntervalSince(selection)) < abs($1.x.timeIntervalSince(selection))
        }
    }

    private var completePoints: [HistoryPoint] {
        points.filter { !$0.isPartial }
    }

    // Consecutive buckets form a line; buckets with no value break it.
    private var segments: [[HistoryPoint]] {
        Dictionary(grouping: completePoints, by: \.segment)
            .sorted { $0.key < $1.key }
            .map(\.value)
    }

    // Lines alone get unreadable dots once many buckets are on screen.
    private var showsAllPoints: Bool {
        let bucketLength: TimeInterval = switch interval {
        case .week: 7 * 86_400
        case .twoWeeks: 14 * 86_400
        case .month: 30 * 86_400
        }
        return visibleLength / bucketLength <= 60
    }

    private var axisStride: (component: Calendar.Component, count: Int, format: Date.FormatStyle) {
        let days = visibleLength / 86_400
        if days <= 200 { return (.month, 1, .dateTime.month(.abbreviated)) }
        if days <= 400 { return (.month, 3, .dateTime.month(.abbreviated)) }
        if days <= 800 { return (.month, 6, .dateTime.month(.abbreviated).year(.twoDigits)) }
        return (.year, 1, .dateTime.year())
    }

    // Pace ticks land on whole half-minutes or minutes; other metrics use
    // the automatic decimal steps.
    private var yAxisValues: AxisMarkValues {
        guard metric == .pace, activity == .run,
              let low = points.map(\.value).min(), let high = points.map(\.value).max() else {
            return .automatic
        }
        return .stride(by: high - low > 150 ? 60 : 30)
    }

    private func label(for point: HistoryPoint) -> String {
        switch interval {
        case .week, .twoWeeks:
            let lastDay = point.end.addingTimeInterval(-43_200)
            return "\(shortDateFormatter.string(from: point.start)) – \(shortDateFormatter.string(from: lastDay))"
        case .month:
            return monthLabelFormatter.string(from: point.start)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(metric.title(for: activity))
                .font(.title2)
                .bold()

            if needsHeartRateAccess {
                VStack(spacing: 12) {
                    Text("Average heart rate needs access to your heart rate data.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    if heartRateAccessFailed {
                        Text("Couldn’t request access. Please try again.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button("Allow Heart Rate", action: requestHeartRateAccess)
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                chart
                footer
            }
        }
        .padding()
        .glowCard()
    }

    private var chart: some View {
        let inverted = metric.isInverted(for: activity)
        let stride = axisStride
        return Chart {
            // One series per segment, so lines stop at gaps instead of bridging them.
            LinePlot(
                segments.filter { $0.count > 1 }.flatMap { $0 },
                x: .value("Date", \.x), y: .value("Value", \.value), series: .value("Segment", \.segment)
            )
            .foregroundStyle(color)
            .lineStyle(StrokeStyle(lineWidth: 2))

            PointPlot(
                showsAllPoints ? completePoints : segments.filter { $0.count == 1 }.flatMap { $0 },
                x: .value("Date", \.x), y: .value("Value", \.value)
            )
            .foregroundStyle(color)
            .symbolSize(24)

            // The bucket in progress is drawn faded so its dip reads as unfinished.
            if let partial = points.last, partial.isPartial {
                if let previous = completePoints.last, previous.segment == partial.segment {
                    ForEach([previous, partial]) { point in
                        LineMark(
                            x: .value("Date", point.x),
                            y: .value("Value", point.value),
                            series: .value("Series", "partial")
                        )
                    }
                    .foregroundStyle(color.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                }
                PointMark(x: .value("Date", partial.x), y: .value("Value", partial.value))
                    .foregroundStyle(color.opacity(0.5))
                    .symbolSize(24)
            }

            if let selectedPoint {
                RuleMark(x: .value("Selected", selectedPoint.x))
                    .foregroundStyle(color.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                PointMark(x: .value("Date", selectedPoint.x), y: .value("Value", selectedPoint.value))
                    .foregroundStyle(color)
                    .symbolSize(90)
            }
        }
        .chartXScale(domain: domain)
        // Sums start at zero; averages (pace, speed, heart rate) zoom to their range.
        .chartYScale(domain: .automatic(includesZero: metric.isAdditive || metric == .longest, reversed: inverted))
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: visibleLength)
        .chartScrollPosition(x: $scrollX)
        .chartXSelection(value: $selection)
        .chartXAxis {
            AxisMarks(values: .stride(by: stride.component, count: stride.count)) { _ in
                AxisGridLine()
                AxisTick()
                AxisValueLabel(format: stride.format)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: yAxisValues) { value in
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(metric.axisLabel(number, activity: activity))
                    }
                }
                AxisGridLine()
            }
        }
        .frame(height: 160)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let selectedPoint {
                Text(label(for: selectedPoint) + (selectedPoint.isPartial ? " (so far)" : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // A week-long bucket is already a weekly figure.
                valueRow(selectedPoint.value,
                         days: interval == .twoWeeks || interval == .month ? selectedPoint.days : nil)
            } else {
                Text("\(shortDateFormatter.string(from: visibleRange.lowerBound)) – \(shortDateFormatter.string(from: visibleRange.upperBound))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let summary {
                    valueRow(summary, days: visibleLength / 86_400)
                } else {
                    Text("No data")
                        .font(.body)
                        .fontWeight(.semibold)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .insetPanel()
    }

    /// The value, followed by its weekly rate when it's a sum over `days`.
    private func valueRow(_ value: Double, days: Double?) -> some View {
        HStack(spacing: 6) {
            Text(metric.format(value, activity: activity))
                .fontWeight(.semibold)
            if let days, let rate = metric.perWeek(value, days: days) {
                Text("· " + metric.format(rate, activity: activity, perWeek: true))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.body)
    }
}

// MARK: - Card Editor

private struct HistoryCardEditor: View {
    @Binding var cards: [HistoryCard]
    let activity: ActivityMode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(cards) { card in
                    Text(card.metric.title(for: activity))
                }
                .onMove { cards.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { cards.remove(atOffsets: $0) }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle("Charts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        ForEach(HistoryMetric.allCases) { metric in
                            Button(metric.title(for: activity)) {
                                cards.append(HistoryCard(metric: metric))
                            }
                        }
                    } label: {
                        Label("Add Chart", systemImage: "plus")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
