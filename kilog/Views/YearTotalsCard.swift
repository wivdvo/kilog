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

/// This year so far next to last year by the same date. Unlike the chart above
/// it, it doesn't follow the chosen window and interval.
struct YearTotalsCard: View {
    // Nil while older workouts are missing; the card then shows dashes, so the
    // page doesn't jump when the totals arrive.
    let totals: YearTotals?
    let activity: ActivityMode
    let now: Date
    let calendar: Calendar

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

                row("Distance") { String(format: "%.1f km", $0.distanceKm) }
                row("Time") { String(format: "%.1f h", $0.duration / 3600) }
                row(activity == .bike ? "Rides" : "Runs") {
                    "\($0.count)" + (activity == .bike ? " rides" : " runs")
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

    private func row(_ title: LocalizedStringKey, text: (Tally) -> String) -> some View {
        GridRow {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
            value(totals.map { text($0.thisYear) }, year: year)
                .fontWeight(.semibold)
            if showsLastYear {
                value(totals?.lastYear.map(text), year: year - 1)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func value(_ text: String?, year: Int) -> some View {
        Text(text ?? "–")
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityLabel("\(String(year)): \(text ?? "not loaded")")
    }
}
