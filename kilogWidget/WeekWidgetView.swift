//
//  WeekWidgetView.swift
//  kilogWidget
//

import SwiftUI
import WidgetKit

// MARK: - Week Widget View

/// The streak's tree standing on this week's progress, as on the Goals tab,
/// with the distance below it.
struct WeekWidgetView: View {
    let entry: WeekEntry

    var body: some View {
        Group {
            if let week = entry.week {
                WeekView(week: week, activity: entry.activity, oldUpdate: entry.oldUpdate)
            } else {
                Text("Open kilog to update")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        // The app is always dark, and the wood of the tree is almost white.
        .containerBackground(Color(white: 0.137), for: .widget)
        .environment(\.colorScheme, .dark)
    }
}

private struct WeekView: View {
    let week: WidgetSnapshot.Week
    let activity: ActivityMode
    let oldUpdate: Date?
    @Environment(\.widgetFamily) private var family

    /// Toward the streak's goal, like the line under the tree in the app.
    private var progress: Double {
        guard let goal = week.streakGoal else { return 0 }
        return min(1, week.distanceInKm / goal)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { StreakTreeImage(streak: week.streak, size: $0.size) }
                VStack(alignment: .leading, spacing: 0) {
                    Image(systemName: activity == .bike ? "bicycle" : "figure.run")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(activity.displayName)
                    Spacer(minLength: 0)
                    Text("\(week.streak)")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(.orange)
                        .widgetAccentable()
                    Text("streak")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 6)
                }
                .accessibilityElement(children: .combine)
            }
            ground
            if family == .systemMedium {
                HStack(alignment: .firstTextBaseline) {
                    distance
                    Spacer()
                    status
                }
                .padding(.top, 6)
            } else {
                distance.padding(.top, 6)
                status
            }
        }
    }

    private var ground: some View {
        GeometryReader { proxy in
            Capsule().fill(.white.opacity(0.3))
            if progress > 0 {
                Capsule().fill(.orange)
                    .frame(width: max(proxy.size.height, proxy.size.width * progress))
                    .widgetAccentable()
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    private var distance: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(String(format: "%.1f", week.distanceInKm))
                .font(.title2.bold())
            Text(week.goal.map { String(format: "/ %g km", $0) } ?? "km")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var status: some View {
        Text(statusText)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private var statusText: String {
        if let oldUpdate {
            return "Updated " + oldUpdate.formatted(.dateTime.day().month(.abbreviated))
        }
        guard let goal = week.goal else { return "No goal set" }
        let missing = goal - week.distanceInKm
        return missing > 0 ? String(format: "%.1f km to go", missing) : "Goal met"
    }
}

// MARK: - Tree

/// The streak's tree at the bottom right, without the margins it has in the app.
/// An image, because only images keep their colors on a tinted Home Screen.
private struct StreakTreeImage: View {
    let streak: Int
    let size: CGSize
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let image {
            Image(uiImage: image)
                .widgetAccentedRenderingMode(.fullColor)
                .accessibilityHidden(true)
        }
    }

    private var image: UIImage? {
        let renderer = ImageRenderer(content: Canvas { context, size in
            // `TreePainter.layout` leaves 8 points beside the tree and 20 below it.
            var context = context
            context.translateBy(x: -8, y: 0)
            TreePainter(growth: TreeGrowth(weeks: Double(streak)))
                .draw(in: context, size: CGSize(width: size.width + 16, height: size.height + 20))
        }
        .frame(width: size.width, height: size.height))
        renderer.scale = displayScale
        return renderer.uiImage
    }
}

// MARK: - Previews

#Preview(as: .systemSmall) {
    WeekWidget()
} timeline: {
    WeekEntry.sample
    WeekEntry(date: .now, activity: .bike,
              week: WidgetSnapshot.Week(start: .now, end: .now, distanceInKm: 0, goal: nil, streakGoal: nil, streak: 0),
              oldUpdate: .now)
    WeekEntry(date: .now, activity: .run, week: nil)
}

#Preview(as: .systemMedium) {
    WeekWidget()
} timeline: {
    WeekEntry.sample
}
