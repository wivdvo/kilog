//
//  YearTotalsCard.swift
//  kilog
//

import SwiftUI

private let dayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "d MMM"
    return f
}()

private let fullDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "d MMM yyyy"
    return f
}()

/// This year so far next to last year by the same date. It doesn't follow the
/// window and interval of the charts, so it sits above those controls.
struct YearTotalsCard: View {
    // Nil while older workouts are missing; the card then shows dashes, so the
    // charts below don't jump when the totals arrive.
    let totals: YearTotals?
    let activity: ActivityMode
    let now: Date
    let calendar: Calendar

    private static let metrics: [HistoryMetric] = [.distance, .time, .count]

    private var year: Int { calendar.component(.year, from: now) }
    private var showsLastYear: Bool { totals == nil || totals?.lastYear != nil }

    private var range: String {
        let start = calendar.dateInterval(of: .year, for: now)?.start ?? now
        return "\(dayFormatter.string(from: start)) – \(dayFormatter.string(from: now))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Year to Date")
                    .font(.title2)
                    .bold()
                Text(range)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Color.clear
                        .frame(height: 0)
                        .frame(maxWidth: .infinity)
                    Text(String(year))
                    if showsLastYear { Text(String(year - 1)) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

                ForEach(Self.metrics) { metric in
                    GridRow {
                        Text(metric.title(for: activity))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        value(metric, of: totals?.thisYear, year: year)
                            .fontWeight(.semibold)
                        if showsLastYear {
                            value(metric, of: totals?.lastYear, year: year - 1)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .font(.body)
            .monospacedDigit()

            if let start = totals?.lastYearDataStart {
                Text("Your data starts on \(fullDateFormatter.string(from: start)), so \(String(year - 1)) may be incomplete.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .glowCard()
    }

    private func value(_ metric: HistoryMetric, of tally: Tally?, year: Int) -> some View {
        let text = tally.flatMap { metric.value($0, activity: activity) }
            .map { metric.format($0, activity: activity) }
        return Text(text ?? "–")
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityLabel("\(String(year)): \(text ?? "not loaded")")
    }
}
