//
//  DuplicateWorkouts.swift
//  kilog
//

import Foundation
import HealthKit

/// The facts needed to recognize one activity saved to Health more than once,
/// by two apps or twice by the same app. The rules lean toward keeping a
/// workout: losing a real run is worse than counting a copy.
struct WorkoutRecording {
    let id: UUID
    let start: Date
    let end: Date
    let meters: Double
    // The writing app's bundle identifier.
    let source: String

    /// The recordings to leave out so each activity counts once. Of each set of
    /// copies the longest distance stays, whatever order they arrive in.
    static func duplicates(in recordings: [WorkoutRecording]) -> Set<UUID> {
        // Copies overlap, so each recording is only compared with those that
        // start before it ends.
        let sorted = recordings.sorted { $0.start < $1.start }
        var copies: [UUID: [UUID]] = [:]
        for (index, recording) in sorted.enumerated() {
            for other in sorted[(index + 1)...] {
                guard other.start <= recording.end else { break }
                if recording.isSameActivity(as: other) {
                    copies[recording.id, default: []].append(other.id)
                    copies[other.id, default: []].append(recording.id)
                }
            }
        }

        var kept: Set<UUID> = []
        var dropped: Set<UUID> = []
        for recording in recordings.sorted(by: { ($0.meters, $0.id.uuidString) > ($1.meters, $1.id.uuidString) }) {
            // Only a copy of something that counts may be left out.
            if copies[recording.id, default: []].contains(where: kept.contains) {
                dropped.insert(recording.id)
            } else {
                kept.insert(recording.id)
            }
        }
        return dropped
    }

    private func isSameActivity(as other: WorkoutRecording) -> Bool {
        let startGap = abs(start.timeIntervalSince(other.start))
        guard source != other.source else {
            // One app doesn't record two workouts at once, but it can hold two
            // typed in by hand with the same time. Only an exact copy matches.
            return startGap < 1 && abs(end.timeIntervalSince(other.end)) < 1 && abs(meters - other.meters) < 10
        }

        // Both cover nearly the same time. Distances may differ, e.g. on a treadmill.
        let overlap = min(end, other.end).timeIntervalSince(max(start, other.start))
        let lengths = [end.timeIntervalSince(start), other.end.timeIntervalSince(other.start)].sorted()
        let (shorter, longer) = (lengths[0], lengths[1])
        if longer > 0, overlap >= 0.8 * longer { return true }

        // Started together over the same distance, but one was stopped late or
        // leaves out pauses.
        let farther = max(meters, other.meters)
        return startGap <= 120 && shorter > 0 && overlap >= 0.8 * shorter
            && farther > 0 && abs(meters - other.meters) <= 0.1 * farther
    }
}

extension [HKWorkout] {
    /// The workouts without extra copies of the same activity, in the same order.
    func withoutDuplicates() -> [HKWorkout] {
        let duplicates = WorkoutRecording.duplicates(in: map {
            WorkoutRecording(id: $0.uuid, start: $0.startDate, end: $0.endDate,
                             meters: $0.totalDistance?.doubleValue(for: .meter()) ?? 0,
                             source: $0.sourceRevision.source.bundleIdentifier)
        })
        return filter { !duplicates.contains($0.uuid) }
    }
}
