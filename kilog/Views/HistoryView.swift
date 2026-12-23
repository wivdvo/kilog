//
//  HistoryView.swift
//  kilog
//

import SwiftUI
import Charts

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

/// The distance over all Health data, and this year next to the last one.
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
    @Environment(\.scenePhase) private var scenePhase
    // Leading edge of the visible range.
    @State private var scrollX = Date()
    @State private var hasPositioned = false
    @State private var selection: Date?
    @State private var points: [HistoryPoint] = []
    @State private var now = Date()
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

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    private var configuration: HistoryConfiguration? {
        HistoryConfiguration(healthKitManager: healthKitManager, settingsManager: settingsManager)
    }

    // The two sources never overlap: older ones end where the Overview begins.
    private var workouts: [WorkoutSummary] {
        (historyStore.olderWorkouts[activity] ?? []) + (healthKitManager.recentWorkouts[activity] ?? [])
    }

    // Nil until the older workouts are in, because the recent weeks alone would
    // show a total that is too low.
    private var yearTotals: YearTotals? {
        guard historyStore.olderWorkouts[activity] != nil, historyStore.error == nil else { return nil }
        return YearTotals(workouts: workouts, now: Date(), calendar: calendar)
    }

    private var interval: HistoryInterval {
        intervalOverride ?? window.defaultInterval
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
        let interval: HistoryInterval
    }

    private func recomputePoints() {
        now = Date()
        points = HistorySeries.points(workouts: workouts, interval: interval,
                                      from: domainStart, to: now, calendar: calendar)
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
        }
        // Opening the tab is what starts loading older workouts. Going to the
        // background cancels loading, so returning to the app resumes it.
        .task(id: scenePhase == .active ? configuration : nil) {
            guard scenePhase == .active, let configuration else { return }
            await historyStore.load(configuration)
        }
        .onChange(of: PointsKey(workouts: workouts, interval: interval), initial: true) { recomputePoints() }
        .onChange(of: domainStart) { oldStart, _ in
            // Keep today on the right edge while older data arrives, unless
            // the user has scrolled back.
            let oldLength = window.length(domain: max(now.timeIntervalSince(oldStart), 86_400))
            if isPinnedToToday(leading: scrollX, length: oldLength) {
                pinToToday()
            } else {
                // Run and Bike data can start at different times.
                scrollX = max(domainStart, min(scrollX, now.addingTimeInterval(-visibleLength)))
            }
        }
        .onChange(of: window) { oldWindow, _ in
            intervalOverride = nil
            // Keep the right edge where it was.
            let trailing = min(scrollX.addingTimeInterval(oldWindow.length(domain: domainLength)), now)
            scrollX = max(domainStart, trailing.addingTimeInterval(-visibleLength))
            // In the same update as the position: the chart drops a new position
            // when its points are replaced right after it.
            recomputePoints()
        }
        .onAppear {
            let wasPinned = isPinnedToToday(leading: scrollX, length: visibleLength)
            now = Date()
            if !hasPositioned || wasPinned { pinToToday() }
            hasPositioned = true
        }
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

                HistoryDistanceCard(
                    points: points,
                    distanceKm: HistorySeries.distance(of: workouts, from: scrollX,
                                                       to: scrollX.addingTimeInterval(visibleLength)),
                    interval: interval,
                    domain: domainStart...now,
                    visibleLength: visibleLength,
                    visibleRange: scrollX...scrollX.addingTimeInterval(visibleLength),
                    color: settingsManager.primaryColor,
                    showToday: isPinnedToToday(leading: scrollX, length: visibleLength)
                        ? nil : { withAnimation { pinToToday() } },
                    scrollX: $scrollX,
                    selection: $selection
                )

                YearTotalsCard(totals: yearTotals, activity: activity, now: Date(), calendar: calendar)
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

// MARK: - Distance Card

private struct HistoryDistanceCard: View {
    let points: [HistoryPoint]
    /// Over the visible range.
    let distanceKm: Double
    let interval: HistoryInterval
    let domain: ClosedRange<Date>
    let visibleLength: TimeInterval
    let visibleRange: ClosedRange<Date>
    let color: Color
    /// Scrolls back to today. Nil while the chart already ends there.
    let showToday: (() -> Void)?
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
            HStack(alignment: .firstTextBaseline) {
                Text("Distance")
                    .font(.title2)
                    .bold()
                Spacer()
                // Not in the top bar, which would push the page down when it appears.
                if let showToday {
                    Button("Today", action: showToday)
                        .font(.subheadline)
                }
            }

            chart
            footer
        }
        .padding()
        .glowCard()
    }

    private var chart: some View {
        let stride = axisStride
        return Chart {
            LinePlot(completePoints, x: .value("Date", \.x), y: .value("Distance", \.distanceKm))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2))

            // A single point has no line.
            PointPlot(showsAllPoints || completePoints.count == 1 ? completePoints : [],
                      x: .value("Date", \.x), y: .value("Distance", \.distanceKm))
                .foregroundStyle(color)
                .symbolSize(24)

            // The bucket in progress is drawn faded so its dip reads as unfinished.
            if let partial = points.last, partial.isPartial {
                if let previous = completePoints.last {
                    ForEach([previous, partial]) { point in
                        LineMark(
                            x: .value("Date", point.x),
                            y: .value("Distance", point.distanceKm),
                            series: .value("Series", "partial")
                        )
                    }
                    .foregroundStyle(color.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                }
                PointMark(x: .value("Date", partial.x), y: .value("Distance", partial.distanceKm))
                    .foregroundStyle(color.opacity(0.5))
                    .symbolSize(24)
            }

            if let selectedPoint {
                RuleMark(x: .value("Selected", selectedPoint.x))
                    .foregroundStyle(color.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                PointMark(x: .value("Date", selectedPoint.x), y: .value("Distance", selectedPoint.distanceKm))
                    .foregroundStyle(color)
                    .symbolSize(90)
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: .automatic(includesZero: true))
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
            AxisMarks(position: .leading) { value in
                AxisValueLabel {
                    if let km = value.as(Double.self) {
                        // Ticks can fall between whole numbers when the range is narrow.
                        Text(String(format: km.rounded() == km ? "%.0f km" : "%.1f km", km))
                    }
                }
                AxisGridLine()
            }
        }
        .frame(height: 160)
        // A chart that stays keeps its old place when its range changes, so it
        // would no longer match `scrollX`.
        .id(domain.lowerBound)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let selectedPoint {
                Text(label(for: selectedPoint) + (selectedPoint.isPartial ? " (so far)" : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // A week-long bucket is already a weekly figure.
                valueRow(selectedPoint.distanceKm, perWeek: interval == .week ? nil : selectedPoint.perWeek)
            } else {
                Text("\(shortDateFormatter.string(from: visibleRange.lowerBound)) – \(shortDateFormatter.string(from: visibleRange.upperBound))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                valueRow(distanceKm, perWeek: HistorySeries.perWeek(distanceKm, days: visibleLength / 86_400))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .insetPanel()
    }

    /// The distance, followed by its weekly rate.
    private func valueRow(_ km: Double, perWeek: Double?) -> some View {
        HStack(spacing: 6) {
            Text(String(format: "%.1f km", km))
                .fontWeight(.semibold)
            if let perWeek {
                Text(String(format: "· %.1f km/wk", perWeek))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.body)
    }
}
