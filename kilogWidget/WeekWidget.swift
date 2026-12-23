//
//  WeekWidget.swift
//  kilogWidget
//

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Widget

@main
struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSnapshot.widgetKind, intent: SelectActivityIntent.self,
                               provider: WeekProvider()) { entry in
            WeekWidgetView(entry: entry)
        }
        .configurationDisplayName("This Week")
        .description("Your distance, weekly goal and streak.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Configuration

nonisolated extension ActivityMode: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"
    static let caseDisplayRepresentations: [ActivityMode: DisplayRepresentation] = [
        .run: "Run",
        .bike: "Bike"
    ]
}

struct SelectActivityIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Activity"

    @Parameter(title: "Activity", default: .run)
    var activity: ActivityMode
}

// MARK: - Timeline

nonisolated struct WeekEntry: TimelineEntry {
    let date: Date
    let activity: ActivityMode
    /// Nil if the app hasn't saved anything for this date.
    let week: WidgetSnapshot.Week?
    /// When the distance was read, if that is long ago.
    var oldUpdate: Date?

    static let sample = WeekEntry(
        date: .now, activity: .run,
        week: WidgetSnapshot.Week(start: .now, end: .now, distanceInKm: 27.4, goal: 40, streakGoal: 40, streak: 30))
}

nonisolated struct WeekProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeekEntry { .sample }

    func snapshot(for configuration: SelectActivityIntent, in context: Context) async -> WeekEntry {
        let entry = entry(at: .now, from: WidgetSnapshot.load(), for: configuration.activity)
        return context.isPreview && entry.week == nil ? .sample : entry
    }

    func timeline(for configuration: SelectActivityIntent, in context: Context) async -> Timeline<WeekEntry> {
        let now = Date()
        guard let snapshot = WidgetSnapshot.load() else {
            // Nothing saved yet, or the iPhone hasn't been unlocked since it started.
            return Timeline(entries: [entry(at: now, from: nil, for: configuration.activity)],
                            policy: .after(now.addingTimeInterval(3600)))
        }
        let dates = [now] + snapshot.changes(after: now)
        // The app reloads the widget whenever there is something new.
        return Timeline(entries: dates.map { entry(at: $0, from: snapshot, for: configuration.activity) },
                        policy: .never)
    }

    private func entry(at date: Date, from snapshot: WidgetSnapshot?, for chosen: ActivityMode) -> WeekEntry {
        guard let snapshot else { return WeekEntry(date: date, activity: chosen, week: nil) }
        let activity = snapshot.shownActivity(for: chosen)
        guard let week = snapshot.week(at: date, for: activity) else {
            return WeekEntry(date: date, activity: activity, week: nil)
        }
        return WeekEntry(date: date, activity: activity, week: week,
                         oldUpdate: snapshot.isOld(at: date, in: week) ? snapshot.updated : nil)
    }
}
