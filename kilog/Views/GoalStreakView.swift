//
//  GoalStreakView.swift
//  kilog
//

import SwiftUI

// MARK: - Goal Streak View

/// The current goal streak as a growing tree, with the longest streak as a
/// faint outline behind it and this week's distance along the ground.
///
/// Each change plays once: the last streak shown is remembered per activity,
/// and the tree grows, or drops its leaves, from there.
struct GoalStreakView: View {
    let currentStreak: Int
    let longestStreak: Int
    /// This week's share of its goal, from 0 to 1.
    let weekProgress: Double
    /// False until Health data reaches the current week. Until then last week
    /// isn't assessed, and the streak can briefly look broken.
    let isUpToDate: Bool
    private let shownStreakKey: String

    @State private var weeks: Double
    @State private var fall = 0.0
    @State private var isAnimating = false
    @State private var grownCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(currentStreak: Int, longestStreak: Int, weekProgress: Double, isUpToDate: Bool, activity: ActivityMode) {
        self.currentStreak = currentStreak
        self.longestStreak = longestStreak
        self.weekProgress = min(1, max(0, weekProgress))
        self.isUpToDate = isUpToDate
        shownStreakKey = "shownStreak" + (activity == .bike ? "_bike" : "")
        _weeks = State(initialValue: Double(UserDefaults.standard.integer(forKey: shownStreakKey)))
    }

    private struct Update: Equatable {
        let streak: Int
        let isUpToDate: Bool
    }

    private var growth: TreeGrowth { TreeGrowth(weeks: weeks) }
    private var isLongest: Bool { currentStreak > 0 && currentStreak >= longestStreak }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Canvas { context, size in drawGround(in: context, size: size) }
            if !isAnimating, weeks < 20, weekProgress > 0 {
                // What this week is adding, until the wood is complete.
                Canvas { context, size in
                    TreePainter(growth: TreeGrowth(weeks: min(20, weeks + weekProgress)),
                                flatColor: Color(red: 0.79, green: 0.9, blue: 0.66), sizedAs: growth)
                        .draw(in: context, size: size)
                }
                .opacity(0.45)
            }
            GrowingTree(weeks: weeks, fall: fall, record: longestStreak > currentStreak ? longestStreak : 0)
            Text(isLongest ? "longest yet" : "longest \(longestStreak)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.leading, 20)
                .padding(.bottom, 14)
        }
        .frame(height: 300)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goal streak")
        .accessibilityValue("Current \(currentStreak), longest \(longestStreak), \(Int(weekProgress * 100)) percent of this week’s goal")
        .accessibilityIdentifier("goalStreak")
        .sensoryFeedback(.impact(weight: .light), trigger: grownCount)
        .task(id: Update(streak: currentStreak, isUpToDate: isUpToDate)) { await showCurrentStreak() }
    }

    private func drawGround(in context: GraphicsContext, size: CGSize) {
        let layout = TreePainter.layout(in: size)
        let halfWidth = 150 * layout.scale
        let start = CGPoint(x: layout.base.x - halfWidth, y: layout.base.y)
        func line(_ fraction: Double) -> Path {
            Path { path in
                path.move(to: start)
                path.addLine(to: CGPoint(x: start.x + halfWidth * 2 * fraction, y: start.y))
            }
        }
        context.stroke(line(1), with: .color(.white.opacity(0.3)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        if weekProgress > 0 {
            context.stroke(line(weekProgress), with: .color(.orange), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }

    // MARK: Animation

    private func showCurrentStreak() async {
        let target = Double(currentStreak)
        guard isUpToDate, target != weeks else { return }
        // Let the tab settle, and new Health data be assessed, before moving.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }

        UserDefaults.standard.set(currentStreak, forKey: shownStreakKey)
        guard !reduceMotion else {
            weeks = target
            return
        }

        isAnimating = true
        defer { isAnimating = false }
        if target < weeks {
            withAnimation(.linear(duration: 2.6)) { fall = 1 }
            try? await Task.sleep(for: .seconds(2.6))
            weeks = 0
            fall = 0
        }
        guard target > 0 else { return }
        // About a second for one new week, longer when catching up on many.
        let duration = min(8, 1.1 + (target - weeks - 1) * 0.15)
        withAnimation(.easeInOut(duration: duration)) { weeks = target }
        try? await Task.sleep(for: .seconds(duration))
        if !Task.isCancelled { grownCount += 1 }
    }
}

// MARK: - Growing Tree

/// The longest streak's tree. A view of its own, so it is not redrawn with
/// every frame of the current tree.
private struct RecordOutline: View {
    let weeks: Int

    var body: some View {
        Canvas { context, size in
            TreePainter(growth: TreeGrowth(weeks: Double(weeks)), flatColor: .white)
                .draw(in: context, size: size)
        }
    }
}

/// The tree and its week count. Animatable, so every frame draws the tree at
/// an in-between age instead of fading between two pictures.
private struct GrowingTree: View, Animatable {
    var weeks: Double
    var fall: Double
    /// The longest streak to outline, or 0 for none.
    var record = 0

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(weeks, fall) }
        set {
            weeks = newValue.first
            fall = newValue.second
        }
    }

    var body: some View {
        // The bare tree fades out from here on, and the outline fades in.
        let fading = TreeGrowth.progress(fall, from: 0.55, to: 1)
        ZStack(alignment: .bottomLeading) {
            RecordOutline(weeks: record)
                .opacity(0.1 * (fall > 0 ? fading : 1))
            Canvas { context, size in
                TreePainter(growth: TreeGrowth(weeks: weeks), fall: min(1, fall / 0.75))
                    .draw(in: context, size: size)
            }
            .opacity(1 - fading)
            Text("\(fall > 0 ? 0 : Int(weeks.rounded()))")
                .font(.system(size: 50, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.orange)
                .padding(.leading, 20)
                .padding(.bottom, 30)
        }
    }
}

// MARK: - Preview

#Preview {
    ScrollView {
        ForEach([1, 5, 12, 20, 24, 32, 38, 45, 48, 52], id: \.self) { weeks in
            GrowingTree(weeks: Double(weeks), fall: 0)
                .frame(height: 300)
        }
    }
    .preferredColorScheme(.dark)
}
